import 'dart:math';

import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../media/media_server_client.dart';
import '../../../models/trakt/trakt_ids.dart';
import '../../../utils/app_logger.dart';
import '../../../utils/external_ids.dart';
import '../tracker_constants.dart';
import 'trakt_client.dart';
import 'trakt_sync_plan.dart';

/// Plezy+: adds the user's ratings that only Trakt or only the server has to
/// the other side. Ratings that differ stay as they are on both sides.
class TraktRatingSync extends TraktSyncPlan {
  static const _kinds = [MediaKind.movie, MediaKind.show, MediaKind.season, MediaKind.episode];

  final TraktClient _trakt;
  final List<({MediaServerClient client, MediaItem item, int rating})> _toServer;
  final List<({TraktTitle title, int rating})> _toTrakt;

  /// Titles rated differently on both sides, or on copies of the same title.
  final int conflicts;

  /// The time between two writes; Trakt takes one per second.
  final Duration writeInterval;

  TraktRatingSync._(this._trakt, this._toServer, this._toTrakt, this.conflicts, this.writeInterval);

  /// Items on the servers that get a rating, counting every copy and edition.
  int get toServer => _toServer.length;

  /// Titles that get a rating on Trakt.
  int get toTrakt => _toTrakt.length;

  @override
  int get count => toServer + toTrakt;

  /// Compares the ratings of Trakt with those on [servers]. Throws when one of
  /// them does not answer, as ratings would seem to be missing there.
  static Future<TraktRatingSync> prepare({
    required TraktClient trakt,
    required Iterable<MediaServerClient> servers,
    required bool Function(String libraryGlobalKey) isLibraryAllowed,
    Duration writeInterval = const Duration(seconds: 1),
  }) async {
    final onTrakt = <String, int>{};
    for (final kind in _kinds) {
      for (final (:ids, :season, :episode, :rating) in await trakt.getUserRatings(kind)) {
        final title = (kind: kind, ids: ids, season: season, episode: episode);
        for (final key in traktTitleKeys(title)) {
          onTrakt[key] = rating;
        }
      }
    }

    final toServer = <String, ({MediaServerClient client, MediaItem item, int rating})>{};
    final missingOnTrakt = <String, ({TraktTitle title, Set<int> ratings})>{};
    final conflicts = <String>{};

    void compare(MediaServerClient client, MediaItem item, TraktTitle title) {
      final keys = traktTitleKeys(title);
      if (keys.isEmpty) return;
      final rating = _ratingOf(item);
      final traktRating = keys.map((key) => onTrakt[key]).nonNulls.firstOrNull;
      if (rating == null) {
        if (traktRating != null) toServer[item.globalKey] = (client: client, item: item, rating: traktRating);
      } else if (traktRating == null) {
        (missingOnTrakt[keys.first] ??= (title: title, ratings: {})).ratings.add(rating);
      } else if (rating != traktRating) {
        conflicts.add(keys.first);
      }
    }

    // Emby only knows likes.
    final rated = servers.where((client) => client.capabilities.numericUserRating).toList();
    for (final (:client, :library) in await traktSyncLibraries(
      rated,
      kind: MediaKind.movie,
      isLibraryAllowed: isLibraryAllowed,
    )) {
      for (final (:item, :ids) in await fetchAllWithIds(client, library, MediaKind.movie)) {
        compare(client, item, (kind: MediaKind.movie, ids: ids, season: null, episode: null));
      }
    }
    for (final (:client, :library) in await traktSyncLibraries(
      rated,
      kind: MediaKind.show,
      isLibraryAllowed: isLibraryAllowed,
    )) {
      final shows = <String, ExternalIds>{};
      for (final (:item, :ids) in await fetchAllWithIds(client, library, MediaKind.show)) {
        shows[item.id] = ids;
        compare(client, item, (kind: MediaKind.show, ids: ids, season: null, episode: null));
      }
      for (final kind in const [MediaKind.season, MediaKind.episode]) {
        for (final (:item, ids: _) in await fetchAllWithIds(client, library, kind)) {
          final ids = shows[item.grandparentId] ?? shows[item.parentId];
          final isSeason = kind == MediaKind.season;
          final season = isSeason ? item.index : item.parentIndex;
          final episode = isSeason ? null : item.index;
          if (ids == null || season == null || (!isSeason && episode == null)) continue;
          compare(client, item, (kind: kind, ids: ids, season: season, episode: episode));
        }
      }
    }

    final toTrakt = <({TraktTitle title, int rating})>[];
    for (final MapEntry(:key, value: (:title, :ratings)) in missingOnTrakt.entries) {
      if (ratings.length == 1) {
        toTrakt.add((title: title, rating: ratings.single));
      } else {
        conflicts.add(key);
      }
    }
    return TraktRatingSync._(trakt, toServer.values.toList(), toTrakt, conflicts.length, writeInterval);
  }

  @override
  Future<int> run({required void Function(int done) onProgress, required bool Function() isCancelled}) async {
    var failed = await changeAll(
      _toServer,
      (change) => change.client.rate(change.item, change.rating.toDouble()),
      onProgress: onProgress,
      isCancelled: isCancelled,
    );

    var done = _toServer.length;
    var isFirst = true;
    for (final kind in _kinds) {
      final titles = _toTrakt.where((change) => change.title.kind == kind).toList();
      for (var start = 0; start < titles.length; start += TrackerConstants.historyBatchSize) {
        if (isCancelled()) return failed;
        if (!isFirst) await Future<void>.delayed(writeInterval);
        isFirst = false;
        final batch = titles.sublist(start, min(start + TrackerConstants.historyBatchSize, titles.length));
        try {
          failed += await _trakt.addRatingsCountingUnknown(_body(kind, batch));
        } catch (e, st) {
          failed += batch.length;
          appLogger.w('Trakt sync: Trakt did not take the ratings', error: e, stackTrace: st);
        }
        onProgress(done += batch.length);
      }
    }
    return failed;
  }

  static int? _ratingOf(MediaItem item) {
    final rating = item.userRating;
    return rating == null || rating <= 0 ? null : rating.round().clamp(1, 10).toInt();
  }

  /// The body for titles of one [kind], with seasons and episodes below their
  /// show.
  static Map<String, dynamic> _body(MediaKind kind, List<({TraktTitle title, int rating})> changes) {
    if (kind == MediaKind.movie || kind == MediaKind.show) {
      return {
        kind == MediaKind.movie ? 'movies' : 'shows': [
          for (final (:title, :rating) in changes) {'ids': TraktIds.fromExternal(title.ids).toJson(), 'rating': rating},
        ],
      };
    }
    final shows = <String, ({ExternalIds ids, Map<int, Map<String, dynamic>> seasons})>{};
    for (final (:title, :rating) in changes) {
      final show = shows['${title.ids.toJson()}'] ??= (ids: title.ids, seasons: {});
      final season = show.seasons[title.season!] ??= {'number': title.season};
      if (kind == MediaKind.season) {
        season['rating'] = rating;
      } else {
        ((season['episodes'] ??= <Map<String, dynamic>>[]) as List).add({'number': title.episode, 'rating': rating});
      }
    }
    return {
      'shows': [
        for (final show in shows.values)
          {'ids': TraktIds.fromExternal(show.ids).toJson(), 'seasons': show.seasons.values.toList()},
      ],
    };
  }
}
