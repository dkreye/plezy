import 'dart:math';

import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../media/media_server_client.dart';
import '../../../media/plezy_plus.dart';
import '../../../models/trakt/trakt_ids.dart';
import '../../../utils/app_logger.dart';
import '../../../utils/external_ids.dart';
import '../../../utils/watch_state_notifier.dart';
import '../tracker_constants.dart';
import 'trakt_client.dart';
import 'trakt_sync_plan.dart';

typedef _Copy = ({MediaServerClient client, MediaItem item, TraktTitle title});

/// A title watched on a server only, with the last time over all its copies.
class _WatchedTitle {
  final TraktTitle title;
  DateTime? watchedAt;

  _WatchedTitle(this.title);
}

/// Plezy+: marks movies and episodes that are watched on Trakt or on one of the
/// media servers as watched everywhere, and nothing as unwatched. Seasons and
/// shows follow from their episodes: marking them as a whole would include
/// episodes that were not watched.
class TraktWatchedSync extends TraktSyncPlan {
  final TraktClient _trakt;
  final List<({_Copy copy, DateTime? watchedAt})> _toServer;
  final List<_WatchedTitle> _toTrakt;

  /// The time between two writes; Trakt takes one per second.
  final Duration writeInterval;

  TraktWatchedSync._(this._trakt, this._toServer, this._toTrakt, this.writeInterval);

  /// Movies and episodes to mark on the servers, counting every copy and edition.
  int get moviesToServer => _toServer.where((change) => change.copy.title.kind == MediaKind.movie).length;
  int get episodesToServer => _toServer.length - moviesToServer;

  /// Movies and episodes to add to the history of Trakt.
  int get moviesToTrakt => _toTrakt.where((watched) => watched.title.kind == MediaKind.movie).length;
  int get episodesToTrakt => _toTrakt.length - moviesToTrakt;

  @override
  int get count => _toServer.length + _toTrakt.length;

  /// Compares the history of Trakt with the state on [servers]. Throws when one
  /// of them does not answer, as titles would seem to be unwatched there.
  static Future<TraktWatchedSync> prepare({
    required TraktClient trakt,
    required Iterable<MediaServerClient> servers,
    required bool Function(String libraryGlobalKey) isLibraryAllowed,
    Duration writeInterval = const Duration(seconds: 1),
  }) async {
    final onTrakt = <String, ({DateTime? watchedAt})>{};
    void addFromTrakt(TraktTitle title, DateTime? watchedAt) {
      for (final key in traktTitleKeys(title)) {
        onTrakt[key] = (watchedAt: watchedAt);
      }
    }

    for (final (:ids, :watchedAt) in await trakt.getWatchedMovies()) {
      addFromTrakt((kind: MediaKind.movie, ids: ids, season: null, episode: null), watchedAt);
    }
    var hasSpecials = false;
    for (final (:ids, :episodes) in await trakt.getWatchedShows()) {
      for (final MapEntry(key: (:season, :episode), value: watchedAt) in episodes.entries) {
        addFromTrakt((kind: MediaKind.episode, ids: ids, season: season, episode: episode), watchedAt);
        hasSpecials = hasSpecials || season == 0;
      }
    }

    final onServers = <String, _WatchedTitle>{};
    final toTrakt = <_WatchedTitle>[];
    final copies = await _fetchCopies(servers, isLibraryAllowed);
    for (final (client: _, :item, :title) in copies) {
      if (!item.isWatched) continue;
      final keys = traktTitleKeys(title);
      if (keys.isEmpty || keys.any(onTrakt.containsKey)) continue;
      var watched = keys.map((key) => onServers[key]).nonNulls.firstOrNull;
      if (watched == null) {
        watched = _WatchedTitle(title);
        // Trakt has left specials out of its answer. Sending them without
        // knowing that they are missing there would add a play each time.
        if (title.season != 0 || hasSpecials) toTrakt.add(watched);
      }
      for (final key in keys) {
        onServers[key] = watched;
      }
      final seconds = item.lastViewedAt;
      if (seconds == null || seconds <= 0) continue;
      final at = DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
      if (watched.watchedAt?.isBefore(at) ?? true) watched.watchedAt = at;
    }

    final toServer = <String, ({_Copy copy, DateTime? watchedAt})>{};
    for (final copy in copies) {
      if (copy.item.isWatched) continue;
      for (final key in traktTitleKeys(copy.title)) {
        final watchedOnTrakt = onTrakt[key];
        final watchedOnServer = onServers[key];
        if (watchedOnTrakt == null && watchedOnServer == null) continue;
        final watchedAt = watchedOnTrakt != null ? watchedOnTrakt.watchedAt : watchedOnServer?.watchedAt;
        toServer[copy.item.globalKey] = (copy: copy, watchedAt: watchedAt);
        break;
      }
    }
    return TraktWatchedSync._(trakt, toServer.values.toList(), toTrakt, writeInterval);
  }

  /// The movies and episodes of all allowed libraries.
  static Future<List<_Copy>> _fetchCopies(
    Iterable<MediaServerClient> servers,
    bool Function(String libraryGlobalKey) isLibraryAllowed,
  ) async {
    final copies = <_Copy>[];
    for (final (:client, :library) in await traktSyncLibraries(
      servers,
      kind: MediaKind.movie,
      isLibraryAllowed: isLibraryAllowed,
    )) {
      for (final (:item, :ids) in await fetchAllWithIds(client, library, MediaKind.movie)) {
        copies.add((client: client, item: item, title: (kind: MediaKind.movie, ids: ids, season: null, episode: null)));
      }
    }
    for (final (:client, :library) in await traktSyncLibraries(
      servers,
      kind: MediaKind.show,
      isLibraryAllowed: isLibraryAllowed,
    )) {
      final shows = <String, ExternalIds>{
        for (final (:item, :ids) in await fetchAllWithIds(client, library, MediaKind.show)) item.id: ids,
      };
      for (final (:item, ids: _) in await fetchAllWithIds(client, library, MediaKind.episode)) {
        final ids = shows[item.grandparentId];
        final (season, episode) = (item.parentIndex, item.index);
        if (ids == null || season == null || episode == null) continue;
        copies.add((
          client: client,
          item: item,
          title: (kind: MediaKind.episode, ids: ids, season: season, episode: episode),
        ));
      }
    }
    return copies;
  }

  @override
  Future<int> run({required void Function(int done) onProgress, required bool Function() isCancelled}) async {
    var failed = await changeAll(
      _toServer,
      (change) async {
        final (copy: (:client, :item, title: _), :watchedAt) = change;
        await (client as LibrarySyncClient).markWatchedAt(item, watchedAt);
        // Only for the interface: telling the trackers would add a second
        // watch to the history of Trakt.
        WatchStateNotifier().notifyWatched(item: item, cacheServerId: client.cacheServerId, serverAcknowledged: true);
      },
      onProgress: onProgress,
      isCancelled: isCancelled,
    );

    var done = _toServer.length;
    for (var start = 0; start < _toTrakt.length; start += TrackerConstants.historyBatchSize) {
      if (isCancelled()) return failed;
      if (start > 0) await Future<void>.delayed(writeInterval);
      final batch = _toTrakt.sublist(start, min(start + TrackerConstants.historyBatchSize, _toTrakt.length));
      try {
        failed += await _trakt.addToHistoryCountingUnknown(_body(batch));
      } catch (e, st) {
        failed += batch.length;
        appLogger.w('Trakt sync: Trakt did not take the watched titles', error: e, stackTrace: st);
      }
      onProgress(done += batch.length);
    }
    return failed;
  }

  static Map<String, dynamic> _body(List<_WatchedTitle> batch) {
    final movies = <Map<String, dynamic>>[];
    final shows = <String, ({ExternalIds ids, Map<int, List<Map<String, dynamic>>> seasons})>{};
    for (final watched in batch) {
      final title = watched.title;
      // Without a time Trakt would take the present one.
      final watchedAt = watched.watchedAt?.toIso8601String() ?? 'unknown';
      if (title.kind == MediaKind.movie) {
        movies.add({'ids': TraktIds.fromExternal(title.ids).toJson(), 'watched_at': watchedAt});
      } else {
        final show = shows['${title.ids.toJson()}'] ??= (ids: title.ids, seasons: {});
        (show.seasons[title.season!] ??= []).add({'number': title.episode, 'watched_at': watchedAt});
      }
    }
    return {
      if (movies.isNotEmpty) 'movies': movies,
      if (shows.isNotEmpty)
        'shows': [
          for (final show in shows.values)
            {
              'ids': TraktIds.fromExternal(show.ids).toJson(),
              'seasons': [
                for (final MapEntry(key: number, value: episodes) in show.seasons.entries)
                  {'number': number, 'episodes': episodes},
              ],
            },
        ],
    };
  }
}
