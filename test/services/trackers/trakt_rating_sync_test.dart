import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:plezy/services/trackers/tracker_session.dart';
import 'package:plezy/services/trackers/trakt/trakt_client.dart';
import 'package:plezy/services/trackers/trakt/trakt_rating_sync.dart';

import '../../test_helpers/backend_client_fixtures.dart';
import '../../test_helpers/http_fixtures.dart';

Map<String, dynamic> _item(
  String id,
  String type, {
  Map<String, String> ids = const {},
  double? rating,
  int? season,
  int? number,
}) => {
  'Id': id,
  'Type': type,
  'Name': id,
  'ProviderIds': ids,
  'UserData': {'Rating': ?rating},
  if (type == 'Season' || type == 'Episode') 'SeriesId': 'show',
  'ParentIndexNumber': ?season,
  'IndexNumber': ?number,
};

const _show = {
  'ids': {'trakt': 1, 'tvdb': 7},
};

void main() {
  test('adds what is missing on either side and leaves differences alone', () async {
    final library = {
      'Movie': [
        _item('unrated', 'Movie', ids: {'Imdb': 'tt1'}),
        _item('edition', 'Movie', ids: {'Imdb': 'tt1', 'Tmdb': '1'}),
        _item('onlyHere', 'Movie', ids: {'Tmdb': '2'}, rating: 7),
        _item('onlyHereCopy', 'Movie', ids: {'Tmdb': '2'}, rating: 7),
        _item('differs', 'Movie', ids: {'Tmdb': '3'}, rating: 4),
        _item('same', 'Movie', ids: {'Tmdb': '4'}, rating: 9),
        _item('copyA', 'Movie', ids: {'Tmdb': '5'}, rating: 1),
        _item('copyB', 'Movie', ids: {'Tmdb': '5'}, rating: 2),
        _item('noIds', 'Movie', rating: 5),
      ],
      'Series': [
        _item('show', 'Series', ids: {'Tvdb': '7'}, rating: 10),
      ],
      'Season': [_item('s1', 'Season', number: 1, rating: 8), _item('s2', 'Season', number: 2)],
      'Episode': [
        _item('e1', 'Episode', season: 1, number: 1, rating: 6),
        _item('e2', 'Episode', season: 1, number: 2, rating: 5),
        _item('e3', 'Episode', season: 2, number: 1),
      ],
    };
    final onTrakt = {
      'movies': [
        for (final (ids, rating) in [
          ({'imdb': 'tt1'}, 8),
          ({'tmdb': 3}, 5),
          ({'tmdb': 4}, 9),
        ])
          {
            'rating': rating,
            'movie': {'ids': ids},
          },
      ],
      'shows': <Object>[],
      'seasons': [
        {
          'rating': 3,
          'season': {'number': 2},
          'show': _show,
        },
      ],
      'episodes': [
        {
          'rating': 2,
          'episode': {'season': 2, 'number': 1},
          'show': _show,
        },
      ],
    };

    final serverRatings = <String, Object?>{};
    final queries = <Map<String, String>>[];
    final server = testJellyfinClient(
      httpClient: MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'POST') {
          serverRatings[path] = (jsonDecode(request.body) as Map)['Rating'];
          return jsonResponse({});
        }
        if (path == '/Items') {
          queries.add(request.url.queryParameters);
          final items = library[request.url.queryParameters['IncludeItemTypes']]!;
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

    final sent = <Object?>[];
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final trakt = TraktClient(
      TrackerSession(accessToken: 'a', refreshToken: 'r', expiresAt: now + 86400, createdAt: now),
      onSessionInvalidated: () {},
      httpClient: MockClient((request) async {
        if (request.method == 'GET') return jsonResponse(onTrakt[request.url.pathSegments.last]!);
        sent.add(jsonDecode(request.body));
        return jsonResponse({
          'not_found': {
            'movies': <Object>[],
            'shows': sent.length == 2 ? [<String, Object>{}] : <Object>[],
          },
        }, status: 201);
      }),
    );
    addTearDown(trakt.dispose);

    final plan = await TraktRatingSync.prepare(
      trakt: trakt,
      servers: [server],
      isLibraryAllowed: (_) => true,
      writeInterval: Duration.zero,
    );
    expect(queries.map((query) => query['CollapseBoxSetItems']).toSet(), {'false'});
    expect(plan.toServer, 4);
    expect(plan.toTrakt, 5);
    expect(plan.conflicts, 2);
    expect(serverRatings, isEmpty);
    expect(sent, isEmpty);

    var done = 0;
    final failed = await plan.run(onProgress: (value) => done = value, isCancelled: () => false);

    expect(failed, 1, reason: 'Trakt did not know one of the shows');
    expect(done, 9);
    expect(serverRatings.map((path, rating) => MapEntry(path.split('/')[2], rating)), {
      'unrated': 8,
      'edition': 8,
      's2': 3,
      'e3': 2,
    });
    const showIds = {'tvdb': 7};
    expect(sent, [
      {
        'movies': [
          {
            'ids': {'tmdb': 2},
            'rating': 7,
          },
        ],
      },
      {
        'shows': [
          {'ids': showIds, 'rating': 10},
        ],
      },
      {
        'shows': [
          {
            'ids': showIds,
            'seasons': [
              {'number': 1, 'rating': 8},
            ],
          },
        ],
      },
      {
        'shows': [
          {
            'ids': showIds,
            'seasons': [
              {
                'number': 1,
                'episodes': [
                  {'number': 1, 'rating': 6},
                  {'number': 2, 'rating': 5},
                ],
              },
            ],
          },
        ],
      },
    ]);
  });
}
