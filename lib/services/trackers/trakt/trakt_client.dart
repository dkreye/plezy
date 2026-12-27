import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../media/media_kind.dart';
import '../../../models/trakt/trakt_cast_entry.dart';
import '../../../models/trakt/trakt_catalog_entry.dart';
import '../../../models/trakt/trakt_catalog_media.dart';
import '../../../models/trakt/trakt_scrobble_request.dart';
import '../../../models/trakt/trakt_user.dart';
import '../../../utils/app_logger.dart';
import '../../../utils/external_ids.dart';
import '../../../utils/json_utils.dart';
import '../future_coalescer.dart';
import '../tracker.dart';
import '../tracker_constants.dart';
import '../tracker_exceptions.dart';
import '../tracker_http_client.dart';
import '../tracker_session.dart';
import 'trakt_constants.dart';
import '../tracker_page.dart';

/// Plezy+: a movie of the watched history and when it was last watched.
typedef TraktWatchedMovie = ({ExternalIds ids, DateTime? watchedAt});

/// Plezy+: a show of the watched history with its watched episodes.
typedef TraktWatchedShow = ({ExternalIds ids, Map<({int season, int episode}), DateTime?> episodes});

/// Plezy+: a rating of the user. A season or an episode is named by the [ids]
/// of its show and its numbers.
typedef TraktUserRating = ({ExternalIds ids, int? season, int? episode, int rating});

/// HTTP wrapper for the Trakt REST API.
///
/// Holds a [TrackerSession] (refreshed in place on 401). Concurrent 401s are
/// coalesced so we only hit `/oauth/token` once per refresh.
class TraktClient implements DisposableTrackerClient {
  static const Set<int> _scrobbleAllowedStatuses = {200, 201, 409};
  static const Set<int> _permanentRefreshFailureStatuses = {400, 401, 403};
  final _refreshCoalescer = FutureCoalescer<TrackerSession>();

  TrackerSession _session;
  final TrackerHttpClient _http;

  /// Fired when refresh fails permanently (e.g. `invalid_grant`). The provider
  /// uses this to clear the stored session and notify the UI.
  final void Function() onSessionInvalidated;

  /// Fired when refresh succeeds so the provider can persist the rotated access/refresh token pair.
  final void Function(TrackerSession session)? onSessionUpdated;

  TraktClient(
    TrackerSession session, {
    required this.onSessionInvalidated,
    this.onSessionUpdated,
    http.Client? httpClient,
  }) : _session = session,
       _http = TrackerHttpClient(logLabel: 'Trakt', httpClient: httpClient);

  TrackerSession get session => _session;

  @override
  void dispose() => _http.dispose();

  Future<TraktUser> getUserSettings() async {
    final res = await _request('GET', '/users/settings');
    return TraktUser.fromJson(res as Map<String, dynamic>);
  }

  Future<void> scrobbleStart(TraktScrobbleRequest body) =>
      _request('POST', '/scrobble/start', body: body.toJson(), allowStatuses: _scrobbleAllowedStatuses);

  Future<void> scrobblePause(TraktScrobbleRequest body) =>
      _request('POST', '/scrobble/pause', body: body.toJson(), allowStatuses: _scrobbleAllowedStatuses);

  Future<void> scrobbleStop(TraktScrobbleRequest body) =>
      _request('POST', '/scrobble/stop', body: body.toJson(), allowStatuses: _scrobbleAllowedStatuses);

  /// Body shape: see `trackerHistoryBody`.
  Future<void> addToHistory(Map<String, dynamic> body) => _request('POST', '/sync/history', body: body);

  Future<void> removeFromHistory(Map<String, dynamic> body) => _request('POST', '/sync/history/remove', body: body);

  Future<void> addRatings(Map<String, dynamic> body) =>
      _request('POST', '/sync/ratings', body: body, allowStatuses: const {200, 201});

  Future<void> removeRatings(Map<String, dynamic> body) => _request('POST', '/sync/ratings/remove', body: body);

  Future<List<dynamic>> getRatings(String type) async {
    final res = await _request('GET', '/sync/ratings/$type');
    return res is List ? res : const [];
  }

  /// Plezy+: every movie the user has watched (`GET /sync/watched/movies`),
  /// with the time of the last watch.
  Future<List<TraktWatchedMovie>> getWatchedMovies() async {
    final movies = <TraktWatchedMovie>[];
    for (final entry in await _getAllPages('/sync/watched/movies')) {
      final ids = _externalIdsOf(entry['movie']);
      if (ids == null) continue;
      movies.add((ids: ids, watchedAt: _lastWatchedAt(entry)));
    }
    return movies;
  }

  /// Plezy+: every show the user has watched something of (`GET
  /// /sync/watched/shows`), with the watched episodes.
  Future<List<TraktWatchedShow>> getWatchedShows() async {
    const path = '/sync/watched/shows';
    // Trakt leaves the episodes out unless asked, and then caps a page at 100.
    final entries = await _getAllPages(path, extended: 'progress', limit: 100);
    if (entries.isNotEmpty && entries.every((entry) => entry['seasons'] is! List)) {
      throw const FormatException('Trakt: $path came without episodes');
    }
    final shows = <TraktWatchedShow>[];
    for (final entry in entries) {
      final ids = _externalIdsOf(entry['show']);
      final seasons = entry['seasons'];
      if (ids == null || seasons is! List) continue;
      final episodes = <({int season, int episode}), DateTime?>{};
      for (final season in seasons.whereType<Map<String, dynamic>>()) {
        final seasonNumber = flexibleInt(season['number']);
        final seasonEpisodes = season['episodes'];
        if (seasonNumber == null || seasonEpisodes is! List) continue;
        for (final episode in seasonEpisodes.whereType<Map<String, dynamic>>()) {
          final number = flexibleInt(episode['number']);
          if (number == null || flexibleInt(episode['plays']) == 0) continue;
          episodes[(season: seasonNumber, episode: number)] = _lastWatchedAt(episode);
        }
      }
      if (episodes.isNotEmpty) shows.add((ids: ids, episodes: episodes));
    }
    return shows;
  }

  static DateTime? _lastWatchedAt(Map<String, dynamic> entry) {
    final value = entry['last_watched_at'];
    return value is String ? DateTime.tryParse(value) : null;
  }

  /// Plezy+: every rating the user gave to items of [kind] (`GET
  /// /sync/ratings/{type}`). Seasons and episodes come with the ids of their
  /// show and their numbers.
  Future<List<TraktUserRating>> getUserRatings(MediaKind kind) async {
    final (type, key) = switch (kind) {
      MediaKind.movie => ('movies', 'movie'),
      MediaKind.show => ('shows', 'show'),
      MediaKind.season => ('seasons', 'season'),
      MediaKind.episode => ('episodes', 'episode'),
      _ => throw ArgumentError.value(kind, 'kind'),
    };
    final ratings = <TraktUserRating>[];
    for (final entry in await _getAllPages('/sync/ratings/$type')) {
      final media = entry[key];
      final rating = flexibleInt(entry['rating']);
      final ids = _externalIdsOf(kind == MediaKind.movie ? media : entry['show']);
      if (media is! Map || ids == null || rating == null || rating < 1) continue;
      final number = flexibleInt(media['number']);
      ratings.add((
        ids: ids,
        season: kind == MediaKind.episode ? flexibleInt(media['season']) : number,
        episode: kind == MediaKind.episode ? number : null,
        rating: rating,
      ));
    }
    return ratings;
  }

  /// Plezy+: [addRatings] that says how many of the items Trakt does not know.
  Future<int> addRatingsCountingUnknown(Map<String, dynamic> body) => _addCountingUnknown('/sync/ratings', body);

  /// Plezy+: [addToHistory] that says how many of the items Trakt does not know.
  Future<int> addToHistoryCountingUnknown(Map<String, dynamic> body) => _addCountingUnknown('/sync/history', body);

  Future<int> _addCountingUnknown(String path, Map<String, dynamic> body) async {
    final res = await _request('POST', path, body: body, allowStatuses: const {200, 201});
    final notFound = res is Map ? res['not_found'] : null;
    if (notFound is! Map) return 0;
    return notFound.values.whereType<List>().fold<int>(0, (sum, items) => sum + items.length);
  }

  /// Every entry of a list that Trakt answers in pages of at most [limit].
  Future<List<Map<String, dynamic>>> _getAllPages(String path, {String? extended, int limit = 250}) async {
    final query = extended == null ? '' : 'extended=$extended&';
    final entries = <Map<String, dynamic>>[];
    for (var page = 1; ; page++) {
      final res = await _requestResponse('GET', '$path?${query}page=$page&limit=$limit');
      final decoded = TrackerHttpClient.decodeJson(res.body);
      // Without this an unreadable answer would pass for an empty list.
      if (decoded is! List) throw FormatException('Trakt: unexpected answer of $path');
      entries.addAll(decoded.whereType<Map<String, dynamic>>());
      if (decoded.isEmpty || !TrackerPage.fromResponse(res, decoded).hasMore) return entries;
    }
  }

  static ExternalIds? _externalIdsOf(Object? media) {
    final ids = media is Map ? media['ids'] : null;
    if (ids is! Map) return null;
    return ExternalIds(imdb: ids['imdb'] as String?, tmdb: flexibleInt(ids['tmdb']), tvdb: flexibleInt(ids['tvdb']));
  }

  // --- Catalog endpoints (Explore tab) ---

  static const String _catalogExtended = 'extended=full,images';

  /// `GET /sync/watchlist[/{type}/{sort}]`. A null [type] returns all entry
  /// types mixed, in the user's rank order. Pagination is currently optional
  /// on this endpoint; sending page/limit makes Trakt echo X-Pagination
  /// headers.
  Future<TrackerPage<TraktCatalogEntry>> getWatchlist({
    TraktCatalogType? type,
    String sort = 'added',
    int page = 1,
    int limit = 100,
  }) async {
    final path = type == null ? '/sync/watchlist' : '/sync/watchlist/${type.name}/$sort';
    final res = await _requestResponse('GET', '$path?$_catalogExtended&page=$page&limit=$limit');
    return TrackerPage.fromResponse(res, _decodeEntries(res.body));
  }

  /// Items are wrapped as `{watchers, movie|show}`. Public endpoint, but sent
  /// authenticated: the tab only exists with a session and per-user rate
  /// limiting is cleaner than app-level.
  Future<TrackerPage<TraktCatalogEntry>> getTrending(TraktCatalogType type, {int page = 1, int limit = 25}) async {
    final res = await _requestResponse('GET', '/${type.name}/trending?$_catalogExtended&page=$page&limit=$limit');
    return TrackerPage.fromResponse(res, _decodeEntries(res.body));
  }

  /// Returns bare movie/show objects (not wrapped like trending).
  Future<TrackerPage<TraktCatalogMedia>> getPopular(TraktCatalogType type, {int page = 1, int limit = 25}) async {
    final res = await _requestResponse('GET', '/${type.name}/popular?$_catalogExtended&page=$page&limit=$limit');
    return TrackerPage.fromResponse(res, _decodeMedia(res.body));
  }

  /// Personalized recommendations. OAuth-required, limit-only (no pagination).
  Future<List<TraktCatalogMedia>> getRecommended(
    TraktCatalogType type, {
    int limit = 25,
    bool ignoreCollected = false,
    bool ignoreWatchlisted = true,
  }) async {
    final res = await _requestResponse(
      'GET',
      '/recommendations/${type.name}'
          '?$_catalogExtended&limit=$limit&ignore_collected=$ignoreCollected&ignore_watchlisted=$ignoreWatchlisted',
    );
    return _decodeMedia(res.body);
  }

  /// Title search across movies and shows (`GET /search/movie,show`).
  /// Results are wrapped `{type, score, movie|show}` like watchlist entries.
  Future<TrackerPage<TraktCatalogEntry>> searchCatalog(String query, {int page = 1, int limit = 25}) async {
    final res = await _requestResponse(
      'GET',
      '/search/movie,show?query=${Uri.encodeQueryComponent(query)}&$_catalogExtended&page=$page&limit=$limit',
    );
    return TrackerPage.fromResponse(res, _decodeEntries(res.body));
  }

  /// Similar titles (`GET /{movies|shows}/{id}/related`) — bare media
  /// objects of the same type. [id] is a Trakt numeric id or slug.
  Future<List<TraktCatalogMedia>> getRelated(TraktCatalogType type, String id, {int limit = 20}) async {
    final res = await _requestResponse('GET', '/${type.name}/$id/related?$_catalogExtended&limit=$limit');
    return _decodeMedia(res.body);
  }

  /// People for a title (`GET /{movies|shows}/{id}/people`). Show requests
  /// include `guest_stars`; Trakt documents that this returns every guest star
  /// with at least one episode and can be a lot of data, so callers must bound
  /// the cast they retain.
  Future<TraktPeople> getPeople(TraktCatalogType type, String id) async {
    final extended = type == TraktCatalogType.shows ? '$_catalogExtended,guest_stars' : _catalogExtended;
    final res = await _requestResponse('GET', '/${type.name}/$id/people?$extended');
    final decoded = TrackerHttpClient.decodeJson(res.body);
    if (decoded is! Map) return const TraktPeople();
    return TraktPeople(
      cast: _decodePeopleEntries(decoded['cast']),
      guestStars: _decodePeopleEntries(decoded['guest_stars']),
      crew: _decodeCrewEntries(decoded['crew']),
    );
  }

  /// The Trakt id a TMDB or TVDB id ([idType]) names (`GET /search/{tmdb|tvdb}/{id}?type=movie|show`,
  /// "ID Lookup"), from the first result of [type]'s kind; null when Trakt does not know the title.
  Future<int?> lookupTraktId(String idType, int id, TraktCatalogType type) async {
    final kind = type == TraktCatalogType.movies ? 'movie' : 'show';
    final res = await _getOrNull('/search/$idType/$id?type=$kind');
    if (res == null) return null;
    for (final entry in _decodeEntries(res.body)) {
      if (entry.type == kind) return (type == TraktCatalogType.movies ? entry.movie : entry.show)?.ids.trakt;
    }
    return null;
  }

  /// A title's community rating (`GET /{movies|shows}/{id}/ratings`): the 0-10 average and its votes; null
  /// when Trakt does not know the title. [id] is a Trakt id, slug or IMDb id.
  Future<({double? rating, int? votes})?> getCommunityRating(TraktCatalogType type, String id) async {
    final res = await _getOrNull('/${type.name}/$id/ratings');
    final decoded = res == null ? null : TrackerHttpClient.decodeJson(res.body);
    if (decoded is! Map) return null;
    return (rating: flexibleDouble(decoded['rating']), votes: flexibleInt(decoded['votes']));
  }

  /// Body shape: `{"movies":[{"ids":{...}}],"shows":[{"ids":{...}}]}`.
  Future<void> addToWatchlist(Map<String, dynamic> body) =>
      _request('POST', '/sync/watchlist', body: body, allowStatuses: const {200, 201});

  Future<void> removeFromWatchlist(Map<String, dynamic> body) => _request('POST', '/sync/watchlist/remove', body: body);

  static List<TraktCastEntry> _decodePeopleEntries(Object? raw) {
    if (raw is! List) return const [];
    return [for (final entry in raw.whereType<Map<String, dynamic>>()) TraktCastEntry.fromJson(entry)];
  }

  static List<TraktCastEntry> _decodeCrewEntries(Object? raw) {
    if (raw is! Map) return const [];
    return [
      for (final department in raw.values.whereType<List>())
        for (final entry in department.whereType<Map<String, dynamic>>()) TraktCastEntry.fromJson(entry),
    ];
  }

  static List<TraktCatalogEntry> _decodeEntries(String body) {
    final decoded = TrackerHttpClient.decodeJson(body);
    if (decoded is! List) return const [];
    return [for (final e in decoded.whereType<Map<String, dynamic>>()) TraktCatalogEntry.fromJson(e)];
  }

  static List<TraktCatalogMedia> _decodeMedia(String body) {
    final decoded = TrackerHttpClient.decodeJson(body);
    if (decoded is! List) return const [];
    return [for (final e in decoded.whereType<Map<String, dynamic>>()) TraktCatalogMedia.fromJson(e)];
  }

  /// Refresh the access token. Coalesces concurrent calls so
  /// duplicate POSTs don't race when multiple in-flight requests hit 401.
  Future<TrackerSession> refresh() => _refreshCoalescer.run(_doRefresh);

  Future<TrackerSession> _doRefresh() async {
    final String refreshToken;
    try {
      refreshToken = _session.requireRefreshToken(TrackerService.trakt);
    } on TrackerAuthException catch (e) {
      if (e.isPermanent) onSessionInvalidated();
      rethrow;
    }
    appLogger.d('Trakt: refreshing access token');
    final tokenUri = Uri.parse(TraktConstants.tokenUrl);
    final res = await _http.sendJson(
      'POST',
      tokenUri,
      headers: TraktConstants.headers(),
      body: {
        'refresh_token': refreshToken,
        'client_id': TraktConstants.clientId,
        'client_secret': TraktConstants.clientSecret,
        'grant_type': 'refresh_token',
      },
      timeout: TrackerConstants.refreshTimeout,
      operation: 'Trakt token refresh',
      allowedMethods: const {'POST'},
    );

    if (res.statusCode == 200) {
      final body = json.decode(res.body) as Map<String, dynamic>;
      _session = TrackerSession.fromTokenResponse(TrackerService.trakt, body).copyWith(username: _session.username);
      onSessionUpdated?.call(_session);
      return _session;
    }

    final isPermanent = _permanentRefreshFailureStatuses.contains(res.statusCode);
    if (isPermanent) {
      appLogger.w('Trakt: refresh failed permanently (${res.statusCode}), session invalidated');
      onSessionInvalidated();
    } else {
      appLogger.w('Trakt: refresh failed (${res.statusCode}), will retry later');
    }
    throw TrackerAuthException(
      service: TrackerService.trakt,
      message: 'Refresh failed: HTTP ${res.statusCode}',
      statusCode: res.statusCode,
      isPermanent: isPermanent,
    );
  }

  /// Revoke the access token at Trakt. Best-effort; swallows network errors.
  Future<void> revoke() async {
    try {
      await _http.sendJson(
        'POST',
        Uri.parse(TraktConstants.revokeUrl),
        headers: TraktConstants.headers(),
        body: {
          'token': _session.accessToken,
          'client_id': TraktConstants.clientId,
          'client_secret': TraktConstants.clientSecret,
        },
        timeout: TrackerConstants.revokeTimeout,
        operation: 'Trakt token revoke',
        allowedMethods: const {'POST'},
      );
    } catch (e) {
      appLogger.d('Trakt: revoke failed (non-fatal)', error: e);
    }
  }

  /// Send an authenticated request, refreshing on 401 and retrying once.
  Future<dynamic> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Set<int> allowStatuses = const {200, 201, 204},
  }) async {
    final res = await _requestResponse(method, path, body: body, allowStatuses: allowStatuses);
    return TrackerHttpClient.decodeJson(res.body);
  }

  /// [_request] variant exposing the raw response for callers that need
  /// headers (pagination).
  Future<http.Response> _requestResponse(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Set<int> allowStatuses = const {200, 201, 204},
  }) async {
    if (_session.needsRefresh) {
      try {
        await refresh();
      } catch (_) {
        // Fall through; the request will hit 401 naturally and retry.
      }
    }

    var res = await _send(method, path, body: body);

    if (res.statusCode == 401) {
      // A failed refresh propagates its TrackerAuthException.
      await refresh();
      res = await _send(method, path, body: body);
    }

    if (allowStatuses.contains(res.statusCode)) return res;

    if (res.statusCode == 429) {
      throw TrackerRateLimitException(
        service: TrackerService.trakt,
        retryAfterSeconds: int.tryParse(res.headers['retry-after'] ?? ''),
      );
    }

    throw TrackerApiException(service: TrackerService.trakt, statusCode: res.statusCode);
  }

  /// [_requestResponse] for a read whose 404 means Trakt does not know the title.
  Future<http.Response?> _getOrNull(String path) async {
    try {
      return await _requestResponse('GET', path);
    } on TrackerApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  Future<http.Response> _send(String method, String path, {Map<String, dynamic>? body}) async {
    final uri = Uri.parse('${TraktConstants.apiBase}$path');
    final headers = TraktConstants.headers(accessToken: _session.accessToken);
    return _http.sendJson(
      method,
      uri,
      headers: headers,
      body: body,
      allowedMethods: const {'GET', 'POST', 'PUT', 'DELETE'},
    );
  }
}
