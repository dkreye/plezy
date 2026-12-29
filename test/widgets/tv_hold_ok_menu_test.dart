import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:plezy/database/app_database.dart';
import 'package:plezy/focus/dpad_navigator.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/focus/locked_hub_controller.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/profiles/active_profile_provider.dart';
import 'package:plezy/providers/download_provider.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/providers/offline_mode_provider.dart';
import 'package:plezy/services/download_manager_service.dart';
import 'package:plezy/services/download_storage_service.dart';
import 'package:plezy/services/jellyfin_api_cache.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/overlay_sheet.dart';
import 'package:plezy/widgets/tv_browse_rail.dart';
import 'package:provider/provider.dart';

import '../test_helpers/backend_client_fixtures.dart';
import '../test_helpers/http_fixtures.dart';
import '../test_helpers/media_items.dart';
import '../test_helpers/multi_server_fixtures.dart';
import '../test_helpers/prefs.dart';
import '../test_helpers/profile_stack.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    await TvDetectionService.getInstance();
    TvDetectionService.setForceTVSync(true);
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  tearDown(() {
    TvDetectionService.setForceTVSync(false);
    SelectKeyUpSuppressor.clearSuppression();
  });

  // Plezy+: what a remote does on the home screen of a Jellyfin+ server.
  testWidgets('holding OK on a TV opens the menu that removes a title from Continue Watching', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    JellyfinApiCache.initialize(db);
    final downloadManager = DownloadManagerService(
      database: db,
      storageService: DownloadStorageService.instance,
      clientResolver: (serverId, {clientScopeId}) => null,
    );
    downloadManager.recoveryFuture = Future<void>.value();
    final downloads = DownloadProvider.forTesting(downloadManager: downloadManager, database: db);
    await downloads.ensureInitialized();

    final requests = <String>[];
    final client = testJellyfinClient(
      handler: (request) async {
        requests.add('${request.method} ${request.url.path}');
        return request.method == 'POST' ? http.Response('', 204) : jsonResponse({'Items': <Object>[]});
      },
    );
    final servers = testMultiServer(clients: [client]);
    final offlineMode = OfflineModeProvider(servers.manager);
    final stack = await ProfileStack.create(db: db, withStorage: false);
    final focusMemory = HubFocusMemory();
    addTearDown(() async {
      downloads.dispose();
      downloadManager.dispose();
      await stack.dispose();
      offlineMode.dispose();
      await db.close();
    });

    final movie = testMediaItem(
      id: 'movie-1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.movie,
      title: 'Movie',
      serverId: client.serverId,
    );
    final hub = MediaHub(id: 'continue_watching', title: 'Continue', type: 'movie', items: [movie], size: 1);
    var activations = 0;
    var removals = 0;
    final railKey = GlobalKey<TvBrowseRailState>();

    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<MultiServerProvider>.value(value: servers.provider),
            ChangeNotifierProvider<DownloadProvider>.value(value: downloads),
            ChangeNotifierProvider<ActiveProfileProvider>.value(value: stack.active),
            ChangeNotifierProvider<OfflineModeProvider>.value(value: offlineMode),
          ],
          child: InputModeTracker(
            child: MaterialApp(
              theme: monoTheme(MonoPalette.dark),
              home: Scaffold(
                body: OverlaySheetHost(
                  child: TvBrowseRail(
                    key: railKey,
                    focusMemory: focusMemory,
                    hubs: [hub],
                    iconForHub: (_, _) => Icons.movie_rounded,
                    isContinueWatchingHub: (_) => true,
                    onRemoveFromContinueWatching: () => removals++,
                    onActivateItem: (_, _) async {
                      activations++;
                      return true;
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    railKey.currentState!.requestFocus();
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    final entry = find.text(t.mediaMenu.removeFromContinueWatching);
    expect(entry, findsOneWidget);
    expect(activations, 0);

    await tester.tap(entry);
    await tester.pumpAndSettle();

    expect(requests, contains('POST /Users/user-1/Items/movie-1/HideFromResume'));
    expect(removals, 1);
  });
}
