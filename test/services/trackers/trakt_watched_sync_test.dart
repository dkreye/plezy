import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/services/plex_api_cache.dart';
import 'package:plezy/services/trackers/tracker_session.dart';
import 'package:plezy/services/trackers/trakt/trakt_client.dart';
import 'package:plezy/services/trackers/trakt/trakt_watched_sync.dart';

import '../../test_helpers/backend_client_fixtures.dart';
import '../../test_helpers/http_fixtures.dart';

Map<String, dynamic> _watched({String? imdb, int? tmdb, String at = '2020-05-01T20:00:00.000Z'}) => {
  'plays': 2,
  'last_watched_at': at,
  'movie': {
    'title': 'x',
    'ids': {'trakt': 1, 'imdb': imdb, 'tmdb': tmdb},
  },
};

/// [seasons]: season -> episode -> plays. Watched on the day of the episode in
/// the month of the season.
Map<String, dynamic> _watchedShow(Map<String, Object> ids, Map<int, Map<int, int>> seasons) => {
  'plays': 1,
  'show': {'title': 'x', 'ids': ids},
  'seasons': [
    for (final MapEntry(key: season, value: episodes) in seasons.entries)
      {
        'number': season,
        'episodes': [
          for (final MapEntry(key: episode, value: plays) in episodes.entries)
            {
              'number': episode,
              'plays': plays,
              'last_watched_at': '2021-0${season == 0 ? 1 : season}-0${episode}T20:00:00.000Z',
            },
        ],
      },
  ],
};

TraktClient _trakt(
  List<List<Map<String, dynamic>>> movies, {
  List<List<Map<String, dynamic>>> shows = const [[]],
  List<Uri>? requests,
  List<Object?>? sent,
}) {
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final client = TraktClient(
    TrackerSession(accessToken: 'a', refreshToken: 'r', expiresAt: now + 86400, createdAt: now),
    onSessionInvalidated: () {},
    httpClient: MockClient((request) async {
      requests?.add(request.url);
      if (request.method == 'POST') {
        if (sent == null) fail('nothing may be sent to Trakt');
        expect(request.url.path, '/sync/history');
        sent.add(jsonDecode(request.body));
        return jsonResponse({
          'not_found': {
            'movies': [<String, Object>{}],
          },
        }, status: 201);
      }
      final pages = request.url.path.endsWith('/shows') ? shows : movies;
      final page = int.parse(request.url.queryParameters['page']!);
      final response = jsonResponse(pages[page - 1]);
      return http.Response(
        response.body,
        200,
        headers: {'x-pagination-page': '$page', 'x-pagination-page-count': '${pages.length}'},
      );
    }),
  );
  addTearDown(client.dispose);
  return client;
}

void main() {
  test('reads every page of the watched movies', () async {
    final requests = <Uri>[];
    final movies = await _trakt([
      [_watched(imdb: 'tt1')],
      [_watched(tmdb: 2)],
    ], requests: requests).getWatchedMovies();

    expect(requests.map((uri) => '${uri.path}?${uri.query}'), [
      '/sync/watched/movies?page=1&limit=250',
      '/sync/watched/movies?page=2&limit=250',
    ]);
    expect(movies.map((movie) => movie.ids.imdb ?? '${movie.ids.tmdb}'), ['tt1', '2']);
    expect(movies.first.watchedAt, DateTime.utc(2020, 5, 1, 20));
  });

  test('asks for the episodes of the watched shows', () async {
    final requests = <Uri>[];
    final shows = await _trakt(
      const [[]],
      shows: [
        [
          _watchedShow(
            {'tvdb': 7},
            {
              1: {1: 1, 2: 0},
            },
          ),
        ],
        [
          _watchedShow(
            {'imdb': 'tt9'},
            {
              0: {3: 1},
            },
          ),
        ],
      ],
      requests: requests,
    ).getWatchedShows();

    expect(requests.map((uri) => '${uri.path}?${uri.query}'), [
      '/sync/watched/shows?extended=progress&page=1&limit=100',
      '/sync/watched/shows?extended=progress&page=2&limit=100',
    ]);
    expect(shows.map((show) => show.ids.tvdb), [7, null]);
    expect(shows.first.episodes, {(season: 1, episode: 1): DateTime.utc(2021, 1, 1, 20)});
    expect(shows.last.episodes.keys, [(season: 0, episode: 3)]);
  });

  test('does not take shows without episodes for an empty history', () async {
    final trakt = _trakt(
      const [[]],
      shows: [
        [
          {
            'show': {
              'ids': {'tvdb': 7},
            },
          },
        ],
      ],
    );
    await expectLater(trakt.getWatchedShows(), throwsFormatException);
  });

  test('marks the watched episodes on Jellyfin, but no season or show', () async {
    final marks = <Uri>[];
    final server = testJellyfinClient(
      httpClient: MockClient((request) async {
        if (request.method == 'POST') {
          marks.add(request.url);
          return jsonResponse({'Played': true});
        }
        final query = request.url.queryParameters;
        if (request.url.path != '/Items') {
          return jsonResponse({
            'Items': [
              {'Id': 'shows', 'Name': 'shows', 'Type': 'CollectionFolder', 'CollectionType': 'tvshows'},
            ],
          });
        }
        if (query['IncludeItemTypes'] == 'Series') {
          return jsonResponse({
            'Items': [
              for (final (id, ids) in [
                ('known', {'Tvdb': '7'}),
                ('other', {'Tvdb': '8'}),
              ])
                {'Id': id, 'Type': 'Series', 'Name': id, 'ProviderIds': ids},
            ],
            'TotalRecordCount': 2,
          });
        }
        expect(query, containsPair('IncludeItemTypes', 'Episode'));
        return jsonResponse({
          'Items': [
            for (final (id, show, season, episode, played) in [
              ('s1e1', 'known', 1, 1, false),
              ('s1e1copy', 'known', 1, 1, false),
              ('s1e2', 'known', 1, 2, false),
              ('s2e1', 'known', 2, 1, false),
              ('s2e2played', 'known', 2, 2, true),
              ('otherS1e1', 'other', 1, 1, false),
              ('noNumber', 'known', 1, null, false),
            ])
              {
                'Id': id,
                'Type': 'Episode',
                'Name': id,
                'SeriesId': show,
                'SeasonId': '$show$season',
                'ParentIndexNumber': season,
                'IndexNumber': ?episode,
                'UserData': {'Played': played, 'PlayCount': played ? 1 : 0},
              },
          ],
          'TotalRecordCount': 7,
        });
      }),
    );
    addTearDown(server.close);

    final plan = await TraktWatchedSync.prepare(
      trakt: _trakt(
        const [[]],
        shows: [
          [
            _watchedShow(
              {'tvdb': 7},
              {
                1: {1: 1},
                2: {1: 3, 2: 1},
              },
            ),
          ],
        ],
      ),
      servers: [server],
      isLibraryAllowed: (_) => true,
    );
    expect((plan.moviesToServer, plan.episodesToServer, plan.count), (0, 3, 3));

    expect(await plan.run(onProgress: (_) {}, isCancelled: () => false), 0);
    expect(
      {for (final uri in marks) uri.pathSegments.last: uri.queryParameters['datePlayed']},
      {'s1e1': '2021-01-01T20:00:00.000Z', 's1e1copy': '2021-01-01T20:00:00.000Z', 's2e1': '2021-02-01T20:00:00.000Z'},
    );
  });

  test('marks every unwatched copy on Jellyfin with the time of Trakt, and nothing else', () async {
    final marks = <Uri>[];
    final queries = <Map<String, String>>[];
    final server = testJellyfinClient(
      httpClient: MockClient((request) async {
        if (request.method == 'POST') {
          marks.add(request.url);
          return request.url.path.endsWith('/broken') ? http.Response('', 500) : jsonResponse({'Played': true});
        }
        if (request.url.path == '/Items') {
          queries.add(request.url.queryParameters);
          return jsonResponse({
            'Items': [
              for (final (id, ids) in [
                ('byImdb', {'Imdb': 'tt1'}),
                ('edition', {'Imdb': 'tt1', 'Tmdb': '999'}),
                ('byTmdb', {'Tmdb': '2'}),
                ('broken', {'Tmdb': '2'}),
                ('other', {'Imdb': 'tt3'}),
                ('noIds', <String, String>{}),
              ])
                {'Id': id, 'Type': 'Movie', 'Name': 'x', 'ProviderIds': ids},
            ],
            'TotalRecordCount': 6,
          });
        }
        return jsonResponse({
          'Items': [
            for (final (id, type) in [('films', 'movies'), ('blocked', 'movies'), ('shows', 'tvshows')])
              {'Id': id, 'Name': id, 'Type': 'CollectionFolder', 'CollectionType': type},
          ],
        });
      }),
    );
    addTearDown(server.close);

    final plan = await TraktWatchedSync.prepare(
      trakt: _trakt([
        [_watched(imdb: 'tt1', tmdb: 1), _watched(tmdb: 2)],
      ]),
      servers: [server],
      isLibraryAllowed: (key) => !key.endsWith('blocked'),
    );

    expect(queries.map((query) => query['ParentId']).toSet(), {'films', 'shows'});
    expect(queries.first, containsPair('SortBy', 'SortName'));
    expect(plan.episodesToServer, 0);
    expect(plan.count, 4);
    expect(marks, isEmpty);

    var done = 0;
    expect(await plan.run(onProgress: (value) => done = value, isCancelled: () => false), 1);
    expect(done, 4);
    expect(marks.map((uri) => uri.pathSegments.last).toSet(), {'byImdb', 'edition', 'byTmdb', 'broken'});
    expect(marks.map((uri) => uri.queryParameters['datePlayed']).toSet(), {'2020-05-01T20:00:00.000Z'});
  });

  test('finds movies and episodes on Plex', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    PlexApiCache.initialize(db);
    final marks = <String?>[];
    final server = testPlexClient(
      handler: (request) async {
        final query = request.url.queryParameters;
        switch (request.url.path) {
          case '/:/scrobble':
            marks.add(query['key']);
            return http.Response('', 200);
          case '/library/sections':
            return jsonResponse({
              'MediaContainer': {
                'Directory': [
                  {'key': '1', 'type': 'movie', 'title': 'Filme'},
                  {'key': '2', 'type': 'show', 'title': 'Serien'},
                ],
              },
            });
          case '/library/sections/2/all':
            final isShow = query['type'] == '2';
            if (!isShow) expect(query, containsPair('type', '4'));
            return jsonResponse({
              'MediaContainer': {
                'totalSize': isShow ? 1 : 2,
                'Metadata': isShow
                    ? [
                        {
                          'ratingKey': '20',
                          'type': 'show',
                          'title': 'x',
                          'Guid': [
                            {'id': 'tvdb://7'},
                          ],
                        },
                      ]
                    : [
                        for (final episode in [1, 2])
                          {
                            'ratingKey': '3$episode',
                            'type': 'episode',
                            'title': 'x',
                            'parentRatingKey': '21',
                            'grandparentRatingKey': '20',
                            'parentIndex': 1,
                            'index': episode,
                          },
                      ],
              },
            });
          case '/library/sections/1/all':
            expect(query, containsPair('includeGuids', '1'));
            return jsonResponse({
              'MediaContainer': {
                'totalSize': 3,
                'Metadata': [
                  {
                    'ratingKey': '10',
                    'type': 'movie',
                    'title': 'x',
                    'Guid': [
                      {'id': 'tmdb://2'},
                    ],
                  },
                  {'ratingKey': '11', 'type': 'movie', 'title': 'x', 'guid': 'com.plexapp.agents.imdb://tt1?lang=de'},
                  {'ratingKey': '12', 'type': 'movie', 'title': 'x'},
                ],
              },
            });
          default:
            return jsonResponse({'MediaContainer': <String, Object>{}});
        }
      },
    );
    addTearDown(server.close);

    final plan = await TraktWatchedSync.prepare(
      trakt: _trakt(
        [
          [_watched(imdb: 'tt1'), _watched(tmdb: 2)],
        ],
        shows: [
          [
            _watchedShow(
              {'tvdb': 7},
              {
                1: {2: 1},
              },
            ),
          ],
        ],
      ),
      servers: [server],
      isLibraryAllowed: (_) => true,
    );
    expect(await plan.run(onProgress: (_) {}, isCancelled: () => false), 0);
    expect(marks.toSet(), {'10', '11', '32'});
  });

  test('takes what is watched on a server to Trakt and to the other copies', () async {
    final marks = <String, String?>{};
    Map<String, dynamic> item(String id, String type, {Map<String, String> ids = const {}, String? playedAt}) => {
      'Id': id,
      'Type': type,
      'Name': id,
      'ProviderIds': ids,
      'UserData': {'Played': playedAt != null, 'LastPlayedDate': playedAt == '' ? null : playedAt},
    };
    Map<String, dynamic> episode(String id, int season, int number, {String? playedAt}) => {
      ...item(id, 'Episode', playedAt: playedAt),
      'SeriesId': 'show',
      'ParentIndexNumber': season,
      'IndexNumber': number,
    };
    final library = {
      'Movie': [
        // Three copies, linked by the ids of the first one, sent once with the last time.
        item('both', 'Movie', ids: {'Imdb': 'tt1', 'Tmdb': '1'}, playedAt: '2022-01-01T10:00:00.0000000Z'),
        item('imdb', 'Movie', ids: {'Imdb': 'tt1'}, playedAt: '2022-03-01T10:00:00.0000000Z'),
        item('unwatchedCopy', 'Movie', ids: {'Tmdb': '1'}),
        item('noDate', 'Movie', ids: {'Tmdb': '2'}, playedAt: ''),
        item('known', 'Movie', ids: {'Tmdb': '3'}, playedAt: '2022-01-01T10:00:00.0000000Z'),
        item('unwatched', 'Movie', ids: {'Tmdb': '4'}),
        item('noIds', 'Movie', playedAt: '2022-01-01T10:00:00.0000000Z'),
      ],
      'Series': [
        item('show', 'Series', ids: {'Tvdb': '7'}),
      ],
      'Episode': [
        episode('s0e1', 0, 1, playedAt: '2022-01-01T10:00:00.0000000Z'),
        episode('s1e1', 1, 1, playedAt: '2022-01-01T10:00:00.0000000Z'),
        episode('s1e2', 1, 2, playedAt: '2022-01-02T10:00:00.0000000Z'),
        episode('s1e3', 1, 3),
      ],
    };
    final server = testJellyfinClient(
      httpClient: MockClient((request) async {
        final query = request.url.queryParameters;
        if (request.method == 'POST') {
          marks[request.url.pathSegments.last] = query['datePlayed'];
          return jsonResponse({'Played': true});
        }
        if (request.url.path == '/Items') {
          final items = library[query['IncludeItemTypes']]!;
          return jsonResponse({'Items': items, 'TotalRecordCount': items.length});
        }
        return jsonResponse({
          'Items': [
            for (final type in ['movies', 'tvshows'])
              {'Id': type, 'Name': type, 'Type': 'CollectionFolder', 'CollectionType': type},
          ],
        });
      }),
    );
    addTearDown(server.close);

    Future<List<Object?>> sync({required bool traktKnowsSpecials}) async {
      final sent = <Object?>[];
      final plan = await TraktWatchedSync.prepare(
        trakt: _trakt(
          [
            [_watched(tmdb: 3)],
          ],
          shows: [
            [
              _watchedShow(
                {'tvdb': 7},
                {
                  1: {1: 1},
                  if (traktKnowsSpecials) 0: {9: 1},
                },
              ),
            ],
          ],
          sent: sent,
        ),
        servers: [server],
        isLibraryAllowed: (_) => true,
        writeInterval: Duration.zero,
      );
      expect((plan.moviesToServer, plan.episodesToServer), (1, 0));
      expect((plan.moviesToTrakt, plan.episodesToTrakt), (2, traktKnowsSpecials ? 2 : 1));
      expect(sent, isEmpty);
      var done = 0;
      // The answer names one unknown movie.
      expect(await plan.run(onProgress: (value) => done = value, isCancelled: () => false), 1);
      expect(done, plan.count);
      return sent;
    }

    expect(await sync(traktKnowsSpecials: false), [
      {
        'movies': [
          {
            'ids': {'imdb': 'tt1', 'tmdb': 1},
            'watched_at': '2022-03-01T10:00:00.000Z',
          },
          {
            'ids': {'tmdb': 2},
            'watched_at': 'unknown',
          },
        ],
        'shows': [
          {
            'ids': {'tvdb': 7},
            'seasons': [
              {
                'number': 1,
                'episodes': [
                  {'number': 2, 'watched_at': '2022-01-02T10:00:00.000Z'},
                ],
              },
            ],
          },
        ],
      },
    ]);
    expect(marks, {'unwatchedCopy': '2022-03-01T10:00:00.000Z'});

    // Only then is it certain that Trakt does not have the special yet.
    final withSpecials = (await sync(traktKnowsSpecials: true)).single as Map<String, dynamic>;
    expect(
      (((withSpecials['shows'] as List).single as Map)['seasons'] as List).map((season) => (season as Map)['number']),
      [0, 1],
    );
  });

  test('stops when cancelled', () async {
    final server = testJellyfinClient(
      httpClient: MockClient((request) async {
        if (request.method == 'POST') fail('nothing may be marked');
        return jsonResponse({
          'Items': [
            request.url.path == '/Items'
                ? {
                    'Id': 'a',
                    'Type': 'Movie',
                    'Name': 'x',
                    'ProviderIds': {'Imdb': 'tt1'},
                  }
                : {'Id': 'films', 'Name': 'films', 'Type': 'CollectionFolder', 'CollectionType': 'movies'},
          ],
        });
      }),
    );
    addTearDown(server.close);

    final plan = await TraktWatchedSync.prepare(
      trakt: _trakt([
        [_watched(imdb: 'tt1')],
      ]),
      servers: [server],
      isLibraryAllowed: (_) => true,
    );
    expect(plan.count, 1);
    expect(await plan.run(onProgress: (_) => fail('nothing is done'), isCancelled: () => true), 0);
  });
}
