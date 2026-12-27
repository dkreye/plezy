part of '../../jellyfin_client.dart';

mixin _JellyfinCollectionMethods on _JellyfinClientInternals {
  static const int _collectionsPageSize = 36;
  static const int _membershipBoxSetPageSize = 200;

  /// BoxSets live in a single server-wide collections folder, not under each
  /// library, and the query never asks for that folder: servers where it is
  /// missing, renamed, or recreated with a new id would list nothing while
  /// collections still exist (#2373).
  ///
  /// Plezy+: Jellyfin reads `ParentId` of a real library as "BoxSets with at
  /// least one item from it", which is what the library's Collections tab
  /// shows. An empty [libraryId] asks for every BoxSet. Emby discards the
  /// parameter, so it always lists all.
  @override
  Future<LibraryPage<MediaItem>> fetchCollectionsPage(
    String libraryId, {
    int? start,
    int? size,
    AbortController? abort,
  }) async {
    final s = start ?? 0;
    final pageSize = size ?? _collectionsPageSize;
    final response = await _http.get(
      '/Items',
      queryParameters: {
        'userId': connection.userId,
        'IncludeItemTypes': 'BoxSet',
        if (dialect == MediaBrowserDialect.jellyfin && libraryId.isNotEmpty) 'ParentId': libraryId,
        'Recursive': 'true',
        'StartIndex': s.toString(),
        'Limit': pageSize.toString(),
        'SortBy': 'SortName',
        'SortOrder': 'Ascending',
        'Fields': _browseFields,
        ...jellyfinImageQueryParameters,
      },
      abort: abort,
    );
    throwIfHttpError(response);
    return _pagedItems(
      response.data,
      offset: s,
      requestedSize: pageSize,
      map: (items) => _stampCollectionLibrary(_mapItems(items), libraryId),
    );
  }

  /// Plezy+: [items] with every collection remembering the library it was
  /// listed in, so opening it shows that library's items only.
  @override
  List<MediaItem> _stampCollectionLibrary(List<MediaItem> items, String libraryId) =>
      dialect != MediaBrowserDialect.jellyfin || libraryId.isEmpty
      ? items
      : [
          for (final item in items)
            if (item.kind == MediaKind.collection) item.copyWith(libraryId: libraryId) else item,
        ];

  /// Plezy+: those of [items] that belong to [libraryId], in their order.
  /// `/Items` takes one parent only, so a collection is read whole and its ids
  /// are then narrowed to the library here.
  Future<List<MediaItem>> itemsInLibrary(List<MediaItem> items, String libraryId, {AbortController? abort}) async {
    // Ids travel in the URL, 33 characters each.
    const batchSize = 100;
    final inLibrary = <String>{};
    for (var start = 0; start < items.length; start += batchSize) {
      final response = await _http.get(
        '/Items',
        queryParameters: {
          'userId': connection.userId,
          'ParentId': libraryId,
          'Recursive': 'true',
          'Ids': items.skip(start).take(batchSize).map((item) => item.id).join(','),
          'EnableImages': 'false',
          'EnableUserData': 'false',
          'EnableTotalRecordCount': 'false',
        },
        abort: abort,
      );
      throwIfHttpError(response);
      inLibrary.addAll([
        for (final item in _itemsArray(response.data))
          if (item['Id'] case final String id) id,
      ]);
    }
    return [
      for (final item in items)
        if (inLibrary.contains(item.id)) item,
    ];
  }

  @override
  Future<LibraryPage<MediaItem>> fetchCollectionPage(
    String collectionId, {
    int? start,
    int? size,
    AbortController? abort,
    String? libraryId,
    String? libraryTitle,
  }) async {
    final s = start ?? 0;
    if (dialect == MediaBrowserDialect.jellyfin && libraryId != null && libraryId.isNotEmpty) {
      final all = await drainPages<MediaItem>(
        (start, size) => fetchCollectionPage(collectionId, start: start, size: size, abort: abort),
        pageSize: _membershipBoxSetPageSize,
        abort: abort,
      );
      final items = await itemsInLibrary(all, libraryId, abort: abort);
      final page = items.skip(s);
      return LibraryPage(items: (size == null ? page : page.take(size)).toList(), totalCount: items.length, offset: s);
    }
    final response = await _http.get(
      '/Items',
      queryParameters: {
        'userId': connection.userId,
        'ParentId': collectionId,
        'StartIndex': s.toString(),
        if (size != null) 'Limit': size.toString(),
        'Fields': _browseFields,
        ...jellyfinImageQueryParameters,
      },
      abort: abort,
    );
    throwIfHttpError(response);
    return _pagedItems(response.data, offset: s, requestedSize: size, map: _mapItems);
  }

  /// Plezy+: one row for each collection of the item and library, following
  /// the rules of the Plex rows: the item's own library first, then the others
  /// by name, the smallest collection first. The own row is dropped when it
  /// holds only the item or exactly its editions. [data] is the answer of a
  /// Jellyfin+ server to one request; empty without it.
  @override
  List<MediaHub> _collectionHubs(String id, Object? data, {required Set<String> editionIds}) {
    if (data is! Map<String, dynamic>) return const [];
    try {
      List<({String id, String name, List<String> itemIds})> groupsOf(String key) => [
        for (final group in (data[key] as List).cast<Map<String, dynamic>>())
          (
            id: group['Id'] as String,
            name: group['Name'] as String,
            itemIds: (group['ItemIds'] as List).cast<String>(),
          ),
      ];

      int byName(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());
      final itemsById = {for (final item in _mapItems(_itemsArray(data))) item.id: item};
      final libraries = groupsOf('Libraries')..sort((a, b) => byName(a.name, b.name));
      final idsByLibrary = {for (final library in libraries) library.id: library.itemIds.toSet()};
      final own = libraries.where((library) => idsByLibrary[library.id]!.contains(id)).firstOrNull;
      final ownIds = {id, ...editionIds};

      final groups = <({int size, int otherSize, String title, List<MediaHub> hubs})>[];
      for (final collection in groupsOf('Collections')) {
        final hubs = <MediaHub>[];
        // Libraries can share folders. A row that shows nothing new is left out.
        final shown = <String>{};
        var size = 0;
        var otherSize = 0;
        for (final library in [?own, ...libraries.where((library) => library.id != own?.id)]) {
          final ids = idsByLibrary[library.id]!;
          final items = [
            for (final itemId in collection.itemIds)
              if (ids.contains(itemId)) ?itemsById[itemId],
          ];
          if (items.isEmpty || items.every((item) => shown.contains(item.id))) continue;
          shown.addAll(items.map((item) => item.id));
          if (library.id == own?.id) {
            size = items.length;
            if (items.every((item) => item.id == id)) continue;
            if (items.length == ownIds.length && items.every((item) => ownIds.contains(item.id))) continue;
          } else {
            otherSize += items.length;
          }
          final kinds = {for (final item in items) item.kind};
          hubs.add(
            MediaHub(
              id: 'plezy.collection.${collection.id}.${library.id}',
              identifier: 'plezy.collection',
              title: '${collection.name} <${library.name}>',
              type: kinds.length != 1
                  ? 'mixed'
                  : kinds.first == MediaKind.show
                  ? 'show'
                  : 'movie',
              items: items,
              size: items.length,
              libraryId: library.id,
              serverId: serverId,
              serverName: serverName,
            ),
          );
        }
        if (hubs.isNotEmpty) {
          groups.add((size: size, otherSize: otherSize, title: collection.name, hubs: hubs));
        }
      }
      groups.sort((a, b) {
        final bySize = a.size.compareTo(b.size);
        if (bySize != 0) return bySize;
        final byOtherSize = a.otherSize.compareTo(b.otherSize);
        if (byOtherSize != 0) return byOtherSize;
        final byLength = b.title.length.compareTo(a.title.length);
        return byLength != 0 ? byLength : byName(a.title, b.title);
      });
      return [for (final group in groups) ...group.hubs];
    } catch (e, st) {
      appLogger.w('Failed to load the collections of an item', error: e, stackTrace: st);
      return const [];
    }
  }

  /// Neither dialect has an item → BoxSet lookup before Jellyfin 12.0, so
  /// every BoxSet's children are read, ids only, in the order
  /// [fetchCollectionPage] shows them.
  @override
  Future<List<CollectionMembership>> fetchCollectionMemberships(Set<String> itemIds, {AbortController? abort}) async {
    if (itemIds.isEmpty) return const [];
    final boxSets = await drainPages(
      (start, size) => fetchCollectionsPage('', start: start, size: size, abort: abort),
      pageSize: _membershipBoxSetPageSize,
      abort: abort,
    );
    final memberships = <CollectionMembership>[];
    for (final boxSet in boxSets) {
      final response = await _http.get(
        '/Items',
        queryParameters: {
          'userId': connection.userId,
          'ParentId': boxSet.id,
          'EnableImages': 'false',
          'EnableUserData': 'false',
          'EnableTotalRecordCount': 'false',
        },
        abort: abort,
      );
      throwIfHttpError(response);
      final memberIds = [
        for (final child in _itemsArray(response.data))
          if (child['Id'] case final String id when itemIds.contains(id)) id,
      ];
      if (memberIds.isNotEmpty) memberships.add((collection: boxSet, memberIds: memberIds));
    }
    return memberships;
  }

  @override
  Future<String?> createCollection({
    required String libraryId,
    required String title,
    required List<MediaItem> items,
    MediaKind? itemKind,
  }) async {
    // ParentId is optional on Jellyfin's `/Collections` endpoint — when
    // omitted the server picks a default BoxSet root. We pass libraryId so
    // the new collection lives in the same library as the seeded items.
    final response = await _http.post(
      '/Collections',
      queryParameters: {
        'Name': title,
        if (items.isNotEmpty) 'Ids': items.map((i) => i.id).join(','),
        if (libraryId.isNotEmpty) 'ParentId': libraryId,
      },
    );
    throwIfHttpError(response);
    final data = response.data;
    return data is Map<String, dynamic> ? data['Id'] as String? : null;
  }

  @override
  Future<bool> addToCollection({required String collectionId, required List<MediaItem> items}) async {
    if (items.isEmpty) return true;
    final response = await _http.post(
      '/Collections/${_segment(collectionId)}/Items',
      queryParameters: {'Ids': items.map((i) => i.id).join(',')},
    );
    throwIfHttpError(response);
    return true;
  }

  @override
  Future<bool> removeFromCollection({required String collectionId, required MediaItem item}) async {
    final response = await _http.delete(
      '/Collections/${_segment(collectionId)}/Items',
      queryParameters: {'Ids': item.id},
    );
    throwIfHttpError(response);
    return true;
  }

  @override
  Future<bool> deleteCollection(MediaItem collection) async {
    final response = await _http.delete('/Items/${_segment(collection.id)}');
    throwIfHttpError(response);
    return true;
  }

  @override
  Future<bool> deleteMediaItem(MediaItem item) async {
    final response = await _http.delete('/Items/${_segment(item.id)}');
    throwIfHttpError(response);
    return true;
  }

  /// `/Items?ids=` rather than `/Users/{id}/Items/{id}`: the single-item route
  /// ignores `Fields` and returns the whole dto (measured 33 KB / ~150 ms on a
  /// remote server), while the list route honours it and answers with a ~0.5 KB
  /// body in ~40 ms. Images and user data are switched off for the same reason.
  ///
  /// An id the user cannot see comes back as an empty `Items` array, which is
  /// the same answer as "not allowed" for gating purposes.
  ///
  /// A context menu waits on this, so the probe carries a real wall-clock
  /// ceiling: [MediaServerHttpClient] applies its `timeout` to the connect and
  /// receive phases separately (so it alone would allow roughly double), and
  /// `allowEndpointFailover: false` keeps a dead endpoint from walking the
  /// candidate list while the user holds a long-press. On expiry the request is
  /// aborted rather than left running, and the timeout propagates so the caller
  /// fails closed.
  // No `@override`: like [fetchSeasonEpisodesPage], this satisfies an optional
  // capability interface that the concrete client implements, not a member of
  // the mixin's superclass constraint.
  Future<bool?> fetchDeletePermission(MediaItem item) async {
    final abort = AbortController();
    try {
      final response = await _http
          .get(
            '/Items',
            queryParameters: {
              'ids': item.id,
              'userId': connection.userId,
              'Fields': 'CanDelete',
              'EnableImages': 'false',
              'EnableUserData': 'false',
              'EnableTotalRecordCount': 'false',
            },
            timeout: MediaServerTimeouts.jellyfinDeletePermission,
            abort: abort,
            allowEndpointFailover: false,
          )
          .namedTimeout(MediaServerTimeouts.jellyfinDeletePermission, operation: 'jellyfin delete permission');
      throwIfHttpError(response);
      final items = _itemsArray(response.data);
      if (items.isEmpty) return false;
      return items.first['CanDelete'] as bool?;
    } on TimeoutException catch (e) {
      // Stop the request rather than leave it running, and hand the caller the
      // same exception shape `MediaServerHttpClient` raises for its own
      // per-phase expiries.
      abort.abort();
      throw MediaServerHttpException.from(e);
    }
  }
}
