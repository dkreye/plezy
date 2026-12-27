/// Plezy+ extensions shared by the server backends.
library;

import '../utils/external_ids.dart';
import 'library_query.dart';
import 'media_hub.dart';
import 'media_item.dart';

/// [MediaItem.raw] key of the crew (director, writer, producer): a list of
/// maps with `id`, `tag` (name), `thumb` (photo) and `job` (`director`,
/// `writer`, `producer`). Filled by the Plex and Jellyfin/Emby mappers.
const String mediaCrewRawKey = 'plezyCrew';

/// [MediaItem.raw] key of a Plex item's theme music path (`theme`, else
/// `parentTheme`/`grandparentTheme`). Filled by the Plex mapper.
const String mediaThemeRawKey = 'plezyTheme';

/// A client that can name the theme music of a movie, show or season.
abstract interface class ThemeMusicClient {
  /// A playable URL of the theme music of the item [itemId] (with [raw] its
  /// [MediaItem.raw]), or null when it has none.
  Future<String?> themeMusicUrl(String itemId, {Map<String, Object?>? raw});
}

/// A client that can refresh the metadata of a single item (film, show,
/// season, episode) from the server's agents/providers. Servers refuse it
/// for users without the right to manage the library.
abstract interface class ItemMetadataRefreshClient {
  /// Queue a metadata refresh of [itemId] (and, for a show or season, its
  /// children). The server works in the background; failures throw.
  Future<void> refreshItemMetadata(String itemId);
}

/// A client that can gather a show's crew from its episodes.
abstract interface class ShowCrewClient {
  /// Crew of a show, gathered from its episodes (a show itself carries
  /// none): the [mediaCrewRawKey] list format, most frequent people first,
  /// at most [limit] people.
  Future<List<Map<String, Object?>>> fetchShowCrew(String showId, {int limit = 20});
}

/// A client that delivers the related rows of an item (editions, collections,
/// similar) as they arrive, so that a slow one neither holds up the others nor
/// is lost.
abstract interface class RelatedHubsUpdatesClient {
  /// Each event holds all rows known so far. The first one comes after a short
  /// while at the latest, even without rows; the stream ends once there is
  /// nothing more to expect. Cancelling stops the requests.
  Stream<List<MediaHub>> watchRelatedHubs(String id, {int count = 10});
}

/// An item with the ids other services know it by.
typedef ItemWithIds = ({MediaItem item, ExternalIds ids});

/// A client whose library can be compared with another service.
abstract interface class LibrarySyncClient {
  /// One page of [query] with the external ids of the items, each one singly
  /// (never grouped into collections). Its sort is up to the server.
  Future<LibraryPage<ItemWithIds>> fetchItemsWithIds(String libraryId, LibraryQuery query);

  /// Marks [item] as watched at [watchedAt], where the server can store that
  /// time (Plex cannot), else now. Transport only, like
  /// [MediaServerClient.markWatched].
  Future<void> markWatchedAt(MediaItem item, DateTime? watchedAt);
}

/// A client whose person filmography ([MediaServerClient.fetchPersonMediaPage])
/// lists the acting roles first and the crew roles after them.
abstract interface class PersonRoleSplitClient {
  /// Number of acting roles at the start of the list for [personId], or null
  /// when the list is not split (not loaded yet, or the split failed).
  int? personCastCount(String personId);
}

/// One crew credit of an episode: name, job (`director`, `writer`,
/// `producer`) and, where the server sends them, person id and photo.
typedef EpisodeCrewCredit = ({String name, String job, String? id, String? thumb});

/// A show's crew from the credits of its episodes (one list per episode), in
/// the [mediaCrewRawKey] format: each person once per job, the most frequent
/// people first (ties by name), at most [limit] people. People are told apart
/// by id, or by name where the server sends none.
List<Map<String, Object?>> showCrewFromEpisodes(Iterable<Iterable<EpisodeCrewCredit>> episodes, {int limit = 20}) {
  const jobOrder = ['director', 'writer', 'producer'];
  final counts = <String, int>{};
  final best = <String, EpisodeCrewCredit>{};
  final jobs = <String, Set<String>>{};
  for (final credits in episodes) {
    for (final credit in credits) {
      final name = credit.name.trim();
      if (name.isEmpty) continue;
      final key = credit.id ?? name;
      counts[key] = (counts[key] ?? 0) + 1;
      final known = best[key];
      if (known == null || (known.thumb == null && credit.thumb != null)) best[key] = credit;
      (jobs[key] ??= <String>{}).add(credit.job);
    }
  }
  final keys = counts.keys.toList()
    ..sort((a, b) {
      final byCount = counts[b]!.compareTo(counts[a]!);
      return byCount != 0 ? byCount : best[a]!.name.trim().compareTo(best[b]!.name.trim());
    });
  if (keys.length > limit) keys.removeRange(limit, keys.length);
  return [
    for (final key in keys)
      for (final job in jobOrder)
        if (jobs[key]!.contains(job))
          {'id': best[key]!.id, 'tag': best[key]!.name.trim(), 'thumb': best[key]!.thumb, 'job': job},
  ];
}
