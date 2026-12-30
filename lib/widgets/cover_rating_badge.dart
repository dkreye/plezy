import 'dart:math';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../media/media_item.dart';
import '../media/media_rating.dart';
import '../services/settings_service.dart';
import '../utils/formatters.dart';
import '../utils/platform_detector.dart';
import 'app_icon.dart';
import 'settings_builder.dart';

/// Plezy+: ratings given since the app started. The rows were loaded before
/// and still carry the former value.
class RecentUserRatings extends ChangeNotifier {
  RecentUserRatings._();

  static final instance = RecentUserRatings._();

  final _ratings = <String, ({Set<double> former, double rating})>{};

  /// [previous] and [rating] are 0 for no rating.
  void record(MediaItem item, {required double previous, required double rating}) {
    final former = _ratings[item.globalKey]?.former ?? {item.userRating ?? 0};
    _ratings[item.globalKey] = (former: {...former, previous}, rating: rating);
    notifyListeners();
  }

  /// The user's rating of [item], 0 for none. An item loaded later may have a
  /// newer value from elsewhere, so only the former ones are replaced.
  double ratingOf(MediaItem item) {
    final loaded = item.userRating ?? 0;
    final recent = _ratings[item.globalKey];
    return recent != null && recent.former.contains(loaded) ? recent.rating : loaded;
  }

  @visibleForTesting
  void clear() => _ratings.clear();
}

/// The user's own rating of [item], otherwise the one of the .nfo file.
({double rating, bool isOwn})? _shownRating(MediaItem item) {
  final own = RecentUserRatings.instance.ratingOf(item);
  if (own > 0) return (rating: own, isOwn: true);
  final nfo = item.ratings?.where((rating) => rating.source == nfoRatingSource).firstOrNull?.value;
  return nfo != null && nfo > 0 ? (rating: nfo, isOwn: false) : null;
}

/// Plezy+: the same rating behind a name, such as that of a season. The star of
/// the .nfo file and the number take [color].
class InlineItemRating extends StatelessWidget {
  final MediaItem item;
  final Color color;
  final double fontSize;

  const InlineItemRating({super.key, required this.item, required this.color, required this.fontSize});

  @override
  Widget build(BuildContext context) => SettingValueBuilder<bool>(
    pref: SettingsService.showCoverRatings,
    builder: (context, isShown, _) => !isShown
        ? const SizedBox.shrink()
        : ListenableBuilder(listenable: RecentUserRatings.instance, builder: (context, _) => _buildRating()),
  );

  Widget _buildRating() {
    final shown = _shownRating(item);
    if (shown == null) return const SizedBox.shrink();
    final (:rating, :isOwn) = shown;
    // Dark text means a light background, where amber would hardly show.
    final onLight = ThemeData.estimateBrightnessForColor(color.withValues(alpha: 1)) == Brightness.dark;
    final ownColor = (onLight ? const Color(0xFFB26A00) : Colors.amber).withValues(alpha: color.a);
    return Padding(
      padding: EdgeInsets.only(left: fontSize * 0.5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(Symbols.star_rounded, fill: 1, size: fontSize * 1.15, color: isOwn ? ownColor : color),
          SizedBox(width: fontSize * 0.2),
          Text(
            formatRating(rating),
            style: TextStyle(color: color, fontSize: fontSize, fontWeight: FontWeight.w600, height: 1),
          ),
        ],
      ),
    );
  }
}

/// Plezy+: the rating in the lower left corner of a cover: the user's own with
/// a yellow star, otherwise the one of the .nfo file with a white one.
/// Callers rebuild on [SettingsService.showCoverRatings].
class CoverRatingBadge extends StatelessWidget {
  final MediaItem item;

  const CoverRatingBadge({super.key, required this.item});

  @override
  Widget build(BuildContext context) {
    if (!SettingsService.instance.read(SettingsService.showCoverRatings)) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: RecentUserRatings.instance,
      builder: (context, _) {
        final shown = _shownRating(item);
        if (shown == null) return const SizedBox.shrink();
        final (:rating, :isOwn) = shown;
        return LayoutBuilder(
          builder: (context, constraints) => _buildBadge(rating, isOwn: isOwn, size: constraints.biggest.shortestSide),
        );
      },
    );
  }

  Widget _buildBadge(double rating, {required bool isOwn, required double size}) {
    // Drawn for a cover 104 wide, and at most as large as the rating on the TV
    // detail page. A TV draws it at two thirds, but never too small to read.
    // The gap stays above the progress bar.
    final phoneScale = 0.87 * (size.isFinite ? (size / 104).clamp(0.9, 1.25) : 1.0);
    final scale = PlatformDetector.isTV() ? max(phoneScale * 2 / 3, 2 / 3) : phoneScale;
    return Align(
      alignment: Alignment.bottomLeft,
      child: Container(
        margin: EdgeInsets.only(left: 6 * scale, bottom: 6 * scale),
        padding: EdgeInsets.symmetric(horizontal: 6 * scale, vertical: 3 * scale),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.68),
          borderRadius: BorderRadius.circular(5 * scale),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(Symbols.star_rounded, fill: 1, size: 13 * scale, color: isOwn ? Colors.amber : Colors.white),
            SizedBox(width: 3 * scale),
            Text(
              formatRating(rating),
              textScaler: TextScaler.noScaling,
              style: TextStyle(color: Colors.white, fontSize: 12 * scale, fontWeight: FontWeight.w600, height: 1),
            ),
          ],
        ),
      ),
    );
  }
}
