import '../../../media/library_query.dart';
import '../../../media/media_kind.dart';
import '../../../media/media_library.dart';
import '../../../media/media_server_client.dart';
import '../../../media/plezy_plus.dart';
import '../../../utils/app_logger.dart';
import '../../../utils/external_ids.dart';

/// A movie, show, season or episode the way Trakt names it: a season or an
/// episode by the [ids] of its show and its numbers.
typedef TraktTitle = ({MediaKind kind, ExternalIds ids, int? season, int? episode});

/// One key per id. A movie and a show can have the same number as TMDB id.
List<String> traktTitleKeys(TraktTitle title) => [
  if (title.ids.imdb case final id?) '${title.kind.name}/imdb$id/${title.season}/${title.episode}',
  if (title.ids.tmdb case final id?) '${title.kind.name}/tmdb$id/${title.season}/${title.episode}',
  if (title.ids.tvdb case final id?) '${title.kind.name}/tvdb$id/${title.season}/${title.episode}',
];

/// Plezy+: what a one-time sync with Trakt is going to change.
abstract class TraktSyncPlan {
  /// The number of changes.
  int get count;

  /// Makes the changes and returns how many failed. [onProgress] gets the
  /// number of changes tried so far; [isCancelled] ends the work early.
  Future<int> run({required void Function(int done) onProgress, required bool Function() isCancelled});
}

/// The libraries of [servers] that hold items of [kind], or may do so.
/// Throws when a server does not answer.
Future<List<({MediaServerClient client, MediaLibrary library})>> traktSyncLibraries(
  Iterable<MediaServerClient> servers, {
  required MediaKind kind,
  required bool Function(String libraryGlobalKey) isLibraryAllowed,
}) async => [
  for (final client in servers)
    if (client is LibrarySyncClient)
      for (final library in await client.fetchLibraries())
        if ((library.kind == kind || library.defaultBrowseKinds.contains(kind)) &&
            !library.isShared &&
            isLibraryAllowed(library.globalKey))
          (client: client, library: library),
];

/// Every item of [kind] in a library, with its external ids.
Future<List<ItemWithIds>> fetchAllWithIds(
  MediaServerClient client,
  MediaLibrary library,
  MediaKind kind, {
  List<LibraryFilter> filters = const [],
}) => drainPages(
  (start, size) => (client as LibrarySyncClient).fetchItemsWithIds(
    library.id,
    LibraryQuery(kind: kind, offset: start, limit: size, filters: filters),
  ),
  pageSize: 500,
);

/// Runs [change] on all [items], a few at a time, and returns how many failed.
Future<int> changeAll<T>(
  List<T> items,
  Future<void> Function(T item) change, {
  required void Function(int done) onProgress,
  required bool Function() isCancelled,
}) async {
  var next = 0;
  var done = 0;
  var failed = 0;

  Future<void> work() async {
    while (next < items.length && !isCancelled()) {
      final item = items[next++];
      try {
        await change(item);
      } catch (e, st) {
        failed++;
        appLogger.w('Trakt sync: a change on the server failed', error: e, stackTrace: st);
      }
      onProgress(++done);
    }
  }

  await Future.wait([for (var i = 0; i < 4; i++) work()]);
  return failed;
}
