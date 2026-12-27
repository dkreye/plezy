import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/services/jellyfin_api_cache.dart';

import '../test_helpers/backend_client_fixtures.dart';
import '../test_helpers/http_fixtures.dart';

Map<String, dynamic> _movie(String id, {String? edition, String type = 'Movie'}) => {
  'Id': id,
  'Type': type,
  'Name': 'Movie',
  'Edition': ?edition,
};

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    JellyfinApiCache.initialize(db);
  });

  tearDown(() => db.close());

  Future<List<MediaHub>> related(http.Response editions) {
    final client = testJellyfinClient(
      httpClient: MockClient((request) async {
        if (request.url.path == '/Movies/a/Editions') return editions;
        if (request.url.path == '/Items/a/Similar') {
          return jsonResponse({
            'Items': [_movie('s', edition: 'Final Cut')],
          });
        }
        fail('Unexpected request: ${request.url}');
      }),
    );
    addTearDown(client.close);
    return client.fetchRelatedHubs('a');
  }

  test('puts the editions row first, titled by edition', () async {
    final hubs = await related(
      jsonResponse({
        'Items': [_movie('a'), _movie('b', edition: 'Director\'s Cut')],
      }),
    );

    expect(hubs, hasLength(2));
    expect(hubs.first.identifier, editionsHubIdentifier);
    expect(hubs.first.items.map((e) => e.title), ['<Standard>', 'Director\'s Cut']);
    expect(hubs.first.items.map((e) => e.editionTitle), [null, null]);
    expect(hubs.last.items.single.editionTitle, 'Final Cut');
  });

  test('has an editions row for a series', () async {
    final hubs = await related(
      jsonResponse({
        'Items': [_movie('a', type: 'Series'), _movie('b', type: 'Series', edition: 'Remastered')],
      }),
    );

    expect(hubs.first.identifier, editionsHubIdentifier);
    expect(hubs.first.type, 'show');
    expect(hubs.first.items.map((e) => e.title), ['<Standard>', 'Remastered']);
  });

  test('has no editions row for a single edition or a server without the route', () async {
    final single = await related(
      jsonResponse({
        'Items': [_movie('a')],
      }),
    );
    expect(single.map((h) => h.identifier), ['item.a.similar']);

    final missing = await related(http.Response('', 404));
    expect(missing.map((h) => h.identifier), ['item.a.similar']);
  });
}
