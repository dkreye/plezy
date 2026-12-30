import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/services/jellyfin_client.dart';

import '../test_helpers/backend_client_fixtures.dart';
import '../test_helpers/http_fixtures.dart';

Map<String, dynamic> _item(String id, {String type = 'Movie', String? seriesId, num? percentage}) => {
  'Id': id,
  'Type': type,
  'Name': id,
  'SeriesId': ?seriesId,
  'UserData': {'PlayedPercentage': ?percentage},
};

void main() {
  late List<Map<String, String>> queries;

  JellyfinClient clientFor(List<Map<String, dynamic>> Function(Map<String, String> query) answer) {
    queries = [];
    final client = testJellyfinClient(
      httpClient: MockClient((request) async {
        if (request.url.path != '/Items') return jsonResponse({'Items': <Object>[]});
        queries.add(request.url.queryParameters);
        return jsonResponse({'Items': answer(request.url.queryParameters)});
      }),
    );
    addTearDown(client.close);
    return client;
  }

  Future<List<MediaHub>> load(JellyfinClient client, MediaKind kind) =>
      client.fetchLibraryHubs('lib', libraryName: 'Lib', limit: 3, libraryKind: kind);

  List<String> ids(List<MediaHub> hubs, String row) => [
    for (final item in hubs.singleWhere((hub) => hub.id == 'library.lib.$row').items) item.id,
  ];

  test('a movie library gets released, unseen and seen, never grouped into collections', () async {
    final client = clientFor((query) => [_item(query['SortBy']!)]);
    final hubs = await load(client, MediaKind.movie);

    expect(hubs.map((hub) => hub.id), ['library.lib.released', 'library.lib.unseen', 'library.lib.seen']);
    expect(ids(hubs, 'released'), ['PremiereDate,SortName']);
    expect(ids(hubs, 'unseen'), ['Random']);
    expect(ids(hubs, 'seen'), ['DatePlayed']);
    expect(queries.map((query) => query['CollapseBoxSetItems']).toSet(), {'false'});
    expect(queries.map((query) => query['ParentId']).toSet(), {'lib'});
  });

  test('home gets the same rows without what was seen', () async {
    final client = clientFor((query) => [_item(query['SortBy']!)]);
    final hubs = await client.fetchLibraryHubs(
      'lib',
      libraryName: 'Lib',
      limit: 3,
      libraryKind: MediaKind.movie,
      includePlaybackHubs: false,
    );

    expect(hubs.map((hub) => hub.id), ['library.lib.released', 'library.lib.unseen']);
    expect(queries.map((query) => query['Filters']), isNot(contains('IsPlayed')));
  });

  test('the unseen pick keeps its order and only loses what was seen', () async {
    var left = {'a', 'b', 'c'};
    var draws = 0;
    final client = clientFor((query) {
      if (query['SortBy'] == 'Random') {
        draws++;
        return [
          for (final id in ['c', 'a', 'b']) _item(id),
        ];
      }
      if (query['Ids'] case final picked?) {
        return [for (final id in picked.split(',').where(left.contains).toList()..sort()) _item(id)];
      }
      return const [];
    });

    expect(ids(await load(client, MediaKind.movie), 'unseen'), ['c', 'a', 'b']);
    left = {'b', 'c'};
    expect(ids(await load(client, MediaKind.movie), 'unseen'), ['c', 'b']);
    left = {'b'};
    expect(ids(await load(client, MediaKind.movie), 'unseen'), ['b']);
    expect(draws, 1);
  });

  test('a show library lists one episode per series and tells started from untouched series', () async {
    final client = clientFor(
      (query) => query['IncludeItemTypes'] == 'Episode'
          ? [
              _item('e3', type: 'Episode', seriesId: 's1'),
              _item('e2', type: 'Episode', seriesId: 's1'),
              _item('f1', type: 'Episode', seriesId: 's2'),
            ]
          : [_item('new', type: 'Series', percentage: 0), _item('started', type: 'Series', percentage: 40)],
    );
    final hubs = await load(client, MediaKind.show);

    expect(ids(hubs, 'episodes'), ['e3', 'f1']);
    expect(ids(hubs, 'unseen'), ['new']);
    expect(ids(hubs, 'seenshows'), ['started']);
  });

  test('see all pages a row in a fixed order', () async {
    final client = clientFor((query) => [_item('a')]);
    await client.fetchMoreHubItemsPage('library.lib.unseen', start: 20, size: 10);

    expect(queries.single['SortBy'], 'SortName');
    expect(queries.single['StartIndex'], '20');
    expect(queries.single['EnableTotalRecordCount'], 'true');
  });
}
