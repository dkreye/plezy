import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/services/jellyfin_api_cache.dart';

import '../test_helpers/backend_client_fixtures.dart';
import '../test_helpers/http_fixtures.dart';

Map<String, dynamic> _item(String id) => {'Id': id, 'Type': 'Movie', 'Name': id};

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    JellyfinApiCache.initialize(db);
  });

  tearDown(() => db.close());

  /// The rows of the movie `a`, which has the edition `a2`.
  Future<List<MediaHub>> related(Map<String, List<String>> collections, Map<String, Set<String>> libraries) async {
    final client = testJellyfinClient(
      httpClient: MockClient((request) async {
        final query = request.url.queryParameters;
        final path = request.url.path;
        if (path == '/Movies/a/Editions') {
          return jsonResponse({
            'Items': [_item('a'), _item('a2')],
          });
        }
        if (path == '/Items/a/Similar') return jsonResponse({'Items': <Object>[]});
        expect(path, '/Items/a/Collections/Items');
        expect(query['userId'], isNotEmpty);
        List<Map<String, dynamic>> groups(Map<String, Iterable<String>> source) => [
          for (final MapEntry(:key, :value) in source.entries) {'Id': key, 'Name': key, 'ItemIds': value.toList()},
        ];
        return jsonResponse({
          'Collections': groups(collections),
          'Libraries': groups(libraries),
          'Items': [for (final id in collections.values.expand((ids) => ids).toSet()) _item(id)],
        });
      }),
    );
    addTearDown(client.close);
    final hubs = await client.fetchRelatedHubs('a');
    return hubs.where((hub) => hub.identifier == 'plezy.collection').toList();
  }

  test('has a row per collection and library, the own library first', () async {
    final hubs = await related(
      {
        'Big': ['a', 'b', 'c', 'x'],
        'Small': ['a', 'b'],
      },
      {
        'Fan-Edits': {'x'},
        'Filme': {'a', 'a2', 'b', 'c'},
      },
    );

    expect(hubs.map((hub) => hub.title), ['Small <Filme>', 'Big <Filme>', 'Big <Fan-Edits>']);
    expect(hubs.map((hub) => hub.items.map((item) => item.id).join()), ['ab', 'abc', 'x']);
  });

  test('leaves out what shows nothing new', () async {
    final hubs = await related(
      {
        'Alone': ['a'],
        'Editions': ['a', 'a2'],
        'Shared': ['a', 'b'],
      },
      {
        'Filme': {'a', 'a2', 'b'},
        'Kurzfilme': {'b'},
      },
    );

    expect(hubs.map((hub) => hub.title), ['Shared <Filme>']);
  });
}
