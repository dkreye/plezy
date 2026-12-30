import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_rating.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/app_icon.dart';
import 'package:plezy/widgets/cover_rating_badge.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/prefs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    await TvDetectionService.getInstance();
    TvDetectionService.setForceTVSync(false);
    RecentUserRatings.instance.clear();
  });

  const ratings = [MediaRatingSource(source: 'imdb', value: 7.1), MediaRatingSource(source: nfoRatingSource, value: 8)];
  final movie = testMediaItem(id: 'movie', kind: MediaKind.movie, serverId: 'srv');

  Future<void> pump(WidgetTester tester, MediaItem item, {double width = 104}) => tester.pumpWidget(
    MaterialApp(
      theme: monoTheme(MonoPalette.dark),
      home: Center(
        child: SizedBox(
          width: width,
          height: width * 1.5,
          child: CoverRatingBadge(item: item),
        ),
      ),
    ),
  );

  Color? starColor(WidgetTester tester) => tester
      .widget<AppIcon>(find.byWidgetPredicate((widget) => widget is AppIcon && widget.icon == Symbols.star_rounded))
      .color;

  testWidgets('the own rating is yellow and replaces the white one of the NFO', (tester) async {
    await pump(tester, movie.copyWith(ratings: ratings));
    expect(find.text('8'), findsOneWidget);
    expect(starColor(tester), Colors.white);

    await pump(tester, movie.copyWith(ratings: ratings, userRating: 9));
    expect(find.text('9'), findsOneWidget);
    expect(find.text('8'), findsNothing);
    expect(starColor(tester), Colors.amber);
  });

  testWidgets('has the same distance to the left and the bottom', (tester) async {
    await pump(tester, movie.copyWith(userRating: 10));
    final cover = tester.getRect(find.byType(CoverRatingBadge));
    final badge = tester.getRect(
      find.descendant(of: find.byType(CoverRatingBadge), matching: find.byType(DecoratedBox)),
    );
    expect(badge.left - cover.left, closeTo(5.22, 0.001));
    expect(cover.bottom - badge.bottom, closeTo(5.22, 0.001));
  });

  testWidgets('is smaller on a TV, but stays readable', (tester) async {
    double? fontSize() => tester.widget<Text>(find.text('9')).style?.fontSize;
    final rated = movie.copyWith(userRating: 9);

    await pump(tester, rated, width: 140);
    expect(fontSize(), closeTo(13.05, 0.001));

    TvDetectionService.setForceTVSync(true);
    addTearDown(() => TvDetectionService.setForceTVSync(false));
    await pump(tester, rated, width: 141);
    expect(fontSize(), closeTo(8.7, 0.001));
    await pump(tester, rated, width: 90);
    expect(fontSize(), 8);
  });

  testWidgets('shows nothing without a rating or when switched off', (tester) async {
    await pump(tester, movie.copyWith(ratings: [ratings.first], userRating: 0));
    expect(find.byType(AppIcon), findsNothing);

    await SettingsService.instance.write(SettingsService.showCoverRatings, false);
    await pump(tester, movie.copyWith(userRating: 9));
    expect(find.byType(AppIcon), findsNothing);
  });

  testWidgets('follows a new rating until the item is loaded with another one', (tester) async {
    final rated = movie.copyWith(ratings: ratings, userRating: 5);
    await pump(tester, rated);

    RecentUserRatings.instance.record(rated, previous: 5, rating: 7);
    RecentUserRatings.instance.record(rated, previous: 7, rating: 9);
    await tester.pump();
    expect(find.text('9'), findsOneWidget);

    RecentUserRatings.instance.record(rated, previous: 9, rating: 0);
    await tester.pump();
    expect(find.text('8'), findsOneWidget);
    expect(starColor(tester), Colors.white);

    await pump(tester, rated.copyWith(userRating: 3));
    expect(find.text('3'), findsOneWidget);
  });
}
