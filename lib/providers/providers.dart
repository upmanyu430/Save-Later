import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/bookmark.dart';
import '../models/collection.dart';
import '../repositories/isar_repository.dart';
import '../services/thumbnail_cache_service.dart';
import '../services/thumbnail_preloader.dart';
import '../ui/widgets/bookmark_image.dart';
import '../utils/tag_helper.dart';
import '../utils/url_helper.dart';

final repositoryProvider = Provider<IsarRepository>((ref) {
  return IsarRepository();
});

final metadataFetcherProvider = Provider<MetadataFetcher>((ref) {
  return const UrlHelperMetadataFetcher();
});

final collectionsProvider =
    FutureProvider<List<BookmarkCollection>>((ref) async {
  final repo = ref.watch(repositoryProvider);
  return repo.getCollections();
});

final allCollectionsProvider =
    FutureProvider<List<BookmarkCollection>>((ref) async {
  final repo = ref.watch(repositoryProvider);
  return repo.getAllCollections();
});

final singleCollectionProvider =
    FutureProvider.family<BookmarkCollection?, int>((ref, id) async {
  final repo = ref.watch(repositoryProvider);
  return repo.getCollection(id);
});

final subCollectionsProvider =
    FutureProvider.family<List<BookmarkCollection>, int>((ref, parentId) async {
  final repo = ref.watch(repositoryProvider);
  return repo.getSubCollections(parentId);
});

final bookmarksProvider = FutureProvider<List<Bookmark>>((ref) async {
  final repo = ref.watch(repositoryProvider);
  return repo.getBookmarks();
});

final unsortedBookmarksProvider = FutureProvider<List<Bookmark>>((ref) async {
  final repo = ref.watch(repositoryProvider);
  return repo.getUnsortedBookmarks();
});

final collectionBookmarksProvider =
    FutureProvider.family<List<Bookmark>, int>((ref, collectionId) async {
  final repo = ref.watch(repositoryProvider);
  return repo.getBookmarksByCollection(collectionId);
});

typedef CollectionCountStats = ({int total, int unread});
typedef LibraryCollectionStats = ({
  int unsortedTotal,
  int unsortedUnread,
  Map<int, CollectionCountStats> byCollection,
});

/// Single-pass derived stats for all collections and unsorted saves so folder
/// grids never trigger N separate Isar queries per collection card.
final collectionStatsProvider =
    Provider<AsyncValue<LibraryCollectionStats>>((ref) {
  return ref.watch(bookmarksProvider).whenData((bookmarks) {
    var unsortedTotal = 0;
    var unsortedUnread = 0;
    final byCollection = <int, CollectionCountStats>{};

    for (final b in bookmarks) {
      final colId = b.collection.value?.id;
      if (colId == null) {
        unsortedTotal++;
        if (!b.isRead) {
          unsortedUnread++;
        }
      } else {
        final prev = byCollection[colId];
        byCollection[colId] = (
          total: (prev?.total ?? 0) + 1,
          unread: (prev?.unread ?? 0) + (b.isRead ? 0 : 1),
        );
      }
    }

    return (
      unsortedTotal: unsortedTotal,
      unsortedUnread: unsortedUnread,
      byCollection: byCollection,
    );
  });
});

final allTagsProvider = FutureProvider<List<String>>((ref) async {
  final bookmarks = await ref.watch(bookmarksProvider.future);
  final tagSet = <String>{};
  for (final b in bookmarks) {
    for (final t in b.tags) {
      final clean = t.trim();
      if (clean.isNotEmpty) {
        tagSet.add(clean);
      }
    }
  }
  final sorted = tagSet.toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return sorted;
});

final savingBookmarkIdsProvider = StateProvider<Set<int>>((ref) => {});
final refreshingBookmarkIdsProvider = StateProvider<Set<int>>((ref) => {});

// A notifier to handle adding a bookmark and fetching metadata
class BookmarkNotifier extends StateNotifier<AsyncValue<void>> {
  final Ref ref;
  final MetadataFetcher _metadataFetcher;
  final Set<MetadataCancelToken> _activeMetadataTokens = {};

  BookmarkNotifier(this.ref, {MetadataFetcher? metadataFetcher})
      : _metadataFetcher = metadataFetcher ?? ref.read(metadataFetcherProvider),
        super(const AsyncValue.data(null));

  MetadataCancelToken _createCancelToken() {
    final token = MetadataCancelToken();
    _activeMetadataTokens.add(token);
    return token;
  }

  @override
  void dispose() {
    for (final token in _activeMetadataTokens) {
      token.cancel();
    }
    _activeMetadataTokens.clear();
    super.dispose();
  }

  Future<void> quickSave(String url, {BookmarkCollection? collection, bool isPinned = false}) async {
    state = const AsyncValue.loading();
    try {
      final repo = ref.read(repositoryProvider);

      String cleanUrl = UrlHelper.extractUrl(url) ?? url.trim();
      if (!cleanUrl.startsWith('http://') && !cleanUrl.startsWith('https://')) {
        cleanUrl = 'https://$cleanUrl';
      }

      final initialUri = Uri.tryParse(cleanUrl);
      final initialDomain = initialUri?.host.isNotEmpty == true ? initialUri!.host : cleanUrl;

      // Create initial bookmark immediately so it shows instantly in the grid
      final bookmark = Bookmark()
        ..url = cleanUrl
        ..title = cleanUrl
        ..sourceDomain = initialDomain
        ..createdAt = DateTime.now()
        ..isRead = false
        ..isPinned = isPinned;

      if (collection != null) {
        bookmark.collection.value = collection;
      }

      await repo.addBookmark(bookmark);

      // Track as actively saving
      ref.read(savingBookmarkIdsProvider.notifier).update((set) => {...set, bookmark.id});

      // Invalidate providers so the placeholder appears in the grid immediately
      ref.invalidate(bookmarksProvider);
      ref.invalidate(unsortedBookmarksProvider);
      if (collection != null) {
        ref.invalidate(collectionBookmarksProvider(collection.id));
      }

      state = const AsyncValue.data(null);

      // Trigger background metadata fetching and resolution
      _fetchMetadataAndUpdate(bookmark, cleanUrl, collection);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> _fetchMetadataAndUpdate(
    Bookmark bookmark,
    String cleanUrl,
    BookmarkCollection? collection,
  ) async {
    final cancelToken = _createCancelToken();
    try {
      final repo = ref.read(repositoryProvider);

      // Resolve redirect chains (e.g. share.google, bit.ly, t.co) to canonical target
      final resolvedUrl = await _metadataFetcher.resolveFinalUrl(
        cleanUrl,
        cancelToken: cancelToken,
      );
      if (!mounted || cancelToken.isCancelled) return;

      final cleanUri = Uri.tryParse(cleanUrl);
      final resolvedUri = Uri.tryParse(resolvedUrl);

      final isWrapperOrCrossHost = (cleanUri != null &&
          resolvedUri != null &&
          (cleanUri.host.toLowerCase() != resolvedUri.host.toLowerCase() ||
              UrlHelper.isRedirectWrapper(cleanUrl)));

      final finalUrl = isWrapperOrCrossHost ? resolvedUrl : cleanUrl;
      final targetUri = resolvedUri ?? cleanUri ?? Uri.parse(finalUrl);

      // Attempt to fetch metadata
      String? title;
      String? description;
      String? imageUrl;
      String? sourceDomain = targetUri.host;

      try {
        final data = await _metadataFetcher.fetchMetadata(
          resolvedUrl,
          cancelToken: cancelToken,
        );
        if (!mounted || cancelToken.isCancelled) return;
        if (data != null) {
          if (data.title != null && data.title!.isNotEmpty) {
            title = data.title;
          }
          if (data.description != null && data.description!.isNotEmpty) {
            description = data.description;
          }
          imageUrl = UrlHelper.resolveImageUrl(data.image, resolvedUrl);
        }
      } catch (e) {
        debugPrint('Error fetching metadata: $e');
      }

      if (!mounted || cancelToken.isCancelled) return;

      bookmark.url = finalUrl;
      bookmark.title = title ?? cleanUrl;
      bookmark.description = description;
      // Pages behind bot challenges (AWS WAF, Cloudflare...) send 202/403 and
      // cannot be scraped by any HTTP client, so no og:image exists. Keep a
      // usable preview alive with an automatic page screenshot instead of
      // leaving the background image permanently empty.
      bookmark.imageUrl = imageUrl ?? UrlHelper.fallbackPreviewUrl(finalUrl);
      bookmark.sourceDomain = sourceDomain;

      await repo.updateBookmark(bookmark);
    } catch (e) {
      debugPrint('Error updating bookmark metadata: $e');
    } finally {
      _activeMetadataTokens.remove(cancelToken);
      if (mounted) {
        ref.read(savingBookmarkIdsProvider.notifier).update(
              (set) => set.where((id) => id != bookmark.id).toSet(),
            );
        ref.invalidate(bookmarksProvider);
        ref.invalidate(unsortedBookmarksProvider);
        if (collection != null) {
          ref.invalidate(collectionBookmarksProvider(collection.id));
        }
      }
    }
  }


  Future<void> addTag(Bookmark bookmark, String tag) async {
    final clean = tag.trim();
    if (clean.isEmpty) return;

    // Guard against duplicate variations on the same bookmark
    if (TagHelper.isDuplicate(clean, bookmark.tags)) {
      return;
    }

    // Resolve tag to existing canonical version if available across all bookmarks
    final allBookmarks = await ref.read(bookmarksProvider.future);
    final allExistingTags = <String>{};
    for (final b in allBookmarks) {
      allExistingTags.addAll(b.tags);
    }
    final resolvedTag = TagHelper.resolveTag(clean, allExistingTags);

    final repo = ref.read(repositoryProvider);
    bookmark.tags = List.from(bookmark.tags)..add(resolvedTag);
    await repo.updateBookmark(bookmark);
    ref.invalidate(bookmarksProvider);
    ref.invalidate(unsortedBookmarksProvider);
    ref.invalidate(allTagsProvider);
    if (bookmark.collection.value != null) {
      ref.invalidate(
          collectionBookmarksProvider(bookmark.collection.value!.id));
    }
  }

  static bool _isLocalImagePath(String? raw) {
    if (raw == null) return false;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return false;
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        trimmed.startsWith('//')) {
      return false;
    }
    if (lower.startsWith('file://')) return true;
    return trimmed.startsWith('/') ||
        RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(trimmed);
  }

  Future<void> refreshMetadata(Bookmark bookmark) async {
    final cancelToken = _createCancelToken();
    ref.read(refreshingBookmarkIdsProvider.notifier).update((set) => {...set, bookmark.id});
    try {
      if (bookmark.collection.isAttached && !bookmark.collection.isLoaded) {
        try {
          await bookmark.collection.load();
        } catch (_) {}
      }
      if (!mounted || cancelToken.isCancelled) return;

      String url = UrlHelper.extractUrl(bookmark.url) ?? bookmark.url.trim();
      if (!url.startsWith('http://') && !url.startsWith('https://')) {
        url = 'https://$url';
      }
      final resolvedUrl = await _metadataFetcher.resolveFinalUrl(
        url,
        cancelToken: cancelToken,
      );
      if (!mounted || cancelToken.isCancelled) return;

      final originalUri = Uri.tryParse(url);
      final resolvedUri = Uri.tryParse(resolvedUrl);

      final isWrapperOrCrossHost = (originalUri != null &&
          resolvedUri != null &&
          (originalUri.host.toLowerCase() != resolvedUri.host.toLowerCase() ||
              UrlHelper.isRedirectWrapper(url)));

      if (isWrapperOrCrossHost) {
        bookmark.url = resolvedUrl;
        bookmark.sourceDomain = resolvedUri.host;
      } else {
        bookmark.sourceDomain = (resolvedUri ?? originalUri)?.host ?? bookmark.sourceDomain;
      }

      final data = await _metadataFetcher.fetchMetadata(
        resolvedUrl,
        cancelToken: cancelToken,
      );
      if (!mounted || cancelToken.isCancelled) return;

      if (data != null) {
        if (!bookmark.isTitleCustom &&
            data.title != null &&
            data.title!.isNotEmpty) {
          bookmark.title = data.title!;
        }
        if (data.description != null && data.description!.isNotEmpty) {
          bookmark.description = data.description!;
        }
        final hasProtectedImage =
            bookmark.isImageCustom || _isLocalImagePath(bookmark.imageUrl);
        if (!hasProtectedImage) {
          final resolvedImg = UrlHelper.resolveImageUrl(data.image, resolvedUrl);
          if (resolvedImg != null && resolvedImg.isNotEmpty) {
            bookmark.imageUrl = resolvedImg;
          } else if (bookmark.imageUrl == null ||
              bookmark.imageUrl!.trim().isEmpty) {
            // Page has no og:image and nothing stored — keep a preview alive
            // with an automatic page screenshot instead of leaving it empty.
            bookmark.imageUrl = UrlHelper.fallbackPreviewUrl(resolvedUrl);
          }
        }
      } else if (!bookmark.isImageCustom &&
          !_isLocalImagePath(bookmark.imageUrl) &&
          (bookmark.imageUrl == null || bookmark.imageUrl!.trim().isEmpty)) {
        // Fetch itself failed (bot challenge / network) and nothing is stored
        // yet — fall back to an automatic page screenshot. A previously
        // stored URL is kept as-is: the failure is probably transient.
        bookmark.imageUrl = UrlHelper.fallbackPreviewUrl(resolvedUrl);
      }
      await ref.read(repositoryProvider).updateBookmark(bookmark);
    } catch (e) {
      debugPrint('Error refreshing metadata: $e');
    } finally {
      _activeMetadataTokens.remove(cancelToken);
      if (mounted) {
        ref.read(refreshingBookmarkIdsProvider.notifier).update(
              (set) => set.where((id) => id != bookmark.id).toSet(),
            );
        ref.invalidate(bookmarksProvider);
        ref.invalidate(unsortedBookmarksProvider);
        final colId = bookmark.collection.value?.id;
        if (colId != null) {
          ref.invalidate(collectionBookmarksProvider(colId));
        }
      }
    }
  }

    Future<void> removeTag(Bookmark bookmark, String tag) async {
    final repo = ref.read(repositoryProvider);
    bookmark.tags = List.from(bookmark.tags)..remove(tag);
    await repo.updateBookmark(bookmark);
    ref.invalidate(bookmarksProvider);
    ref.invalidate(unsortedBookmarksProvider);
    ref.invalidate(allTagsProvider);
    if (bookmark.collection.value != null) {
      ref.invalidate(
          collectionBookmarksProvider(bookmark.collection.value!.id));
    }
  }

  Future<void> markAsUnread(Bookmark bookmark) async {
    final repo = ref.read(repositoryProvider);
    if (bookmark.collection.isAttached && !bookmark.collection.isLoaded) {
      try {
        await bookmark.collection.load();
      } catch (_) {}
    }
    bookmark.isRead = false;
    await repo.updateBookmark(bookmark);
    ref.invalidate(bookmarksProvider);
    ref.invalidate(unsortedBookmarksProvider);
    if (bookmark.collection.value != null) {
      ref.invalidate(
          collectionBookmarksProvider(bookmark.collection.value!.id));
    }
  }

  Future<void> markAsRead(Bookmark bookmark) async {
    final repo = ref.read(repositoryProvider);
    if (bookmark.collection.isAttached && !bookmark.collection.isLoaded) {
      try {
        await bookmark.collection.load();
      } catch (_) {}
    }
    bookmark.isRead = true;
    await repo.updateBookmark(bookmark);
    ref.invalidate(bookmarksProvider);
    ref.invalidate(unsortedBookmarksProvider);
    if (bookmark.collection.value != null) {
      ref.invalidate(
          collectionBookmarksProvider(bookmark.collection.value!.id));
    }
  }

  Future<void> togglePin(Bookmark bookmark) async {
    final repo = ref.read(repositoryProvider);
    if (bookmark.collection.isAttached && !bookmark.collection.isLoaded) {
      try {
        await bookmark.collection.load();
      } catch (_) {}
    }
    bookmark.isPinned = !bookmark.isPinned;
    await repo.updateBookmark(bookmark);
    ref.invalidate(bookmarksProvider);
    ref.invalidate(unsortedBookmarksProvider);
    if (bookmark.collection.value != null) {
      ref.invalidate(
          collectionBookmarksProvider(bookmark.collection.value!.id));
    }
  }

  Future<void> moveToCollection(Bookmark bookmark, BookmarkCollection? collection) async {
    await moveBookmarksToCollection([bookmark], collection);
  }

  Future<void> moveBookmarksToCollection(List<Bookmark> bookmarks, BookmarkCollection? collection) async {
    if (bookmarks.isEmpty) return;
    final repo = ref.read(repositoryProvider);
    final oldCollectionIds = <int>{};
    for (final bookmark in bookmarks) {
      if (bookmark.collection.isAttached && !bookmark.collection.isLoaded) {
        try {
          await bookmark.collection.load();
        } catch (_) {}
      }
      final oldId = bookmark.collection.value?.id;
      if (oldId != null && (collection == null || oldId != collection.id)) {
        oldCollectionIds.add(oldId);
      }
      bookmark.collection.value = collection;
    }
    await repo.updateBookmarks(bookmarks);
    ref.invalidate(bookmarksProvider);
    ref.invalidate(unsortedBookmarksProvider);
    if (collection != null) {
      ref.invalidate(collectionBookmarksProvider(collection.id));
    }
    for (final oldId in oldCollectionIds) {
      ref.invalidate(collectionBookmarksProvider(oldId));
    }
  }

  Future<void> removeFromCollection(Bookmark bookmark) async {
    await moveToCollection(bookmark, null);
  }

  Future<void> removeBookmarksFromCollection(List<Bookmark> bookmarks) async {
    await moveBookmarksToCollection(bookmarks, null);
  }

  Future<void> updateNotes(Bookmark bookmark, String notes) async {
    final repo = ref.read(repositoryProvider);
    bookmark.notes = notes;
    await repo.updateBookmark(bookmark);
    ref.invalidate(bookmarksProvider);
    ref.invalidate(unsortedBookmarksProvider);
    if (bookmark.collection.value != null) {
      ref.invalidate(
          collectionBookmarksProvider(bookmark.collection.value!.id));
    }
  }

  Future<void> updateTitle(Bookmark bookmark, String title) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return;
    final repo = ref.read(repositoryProvider);
    if (bookmark.collection.isAttached && !bookmark.collection.isLoaded) {
      try {
        await bookmark.collection.load();
      } catch (_) {}
    }
    bookmark.title = trimmed;
    bookmark.isTitleCustom = true;
    await repo.updateBookmark(bookmark);
    ref.invalidate(bookmarksProvider);
    ref.invalidate(unsortedBookmarksProvider);
    if (bookmark.collection.value != null) {
      ref.invalidate(
          collectionBookmarksProvider(bookmark.collection.value!.id));
    }
  }

  Future<void> updateImageUrl(
    Bookmark bookmark,
    String? imageUrl, {
    bool isCustom = true,
  }) async {
    final repo = ref.read(repositoryProvider);
    if (bookmark.collection.isAttached && !bookmark.collection.isLoaded) {
      try {
        await bookmark.collection.load();
      } catch (_) {}
    }
    bookmark.imageUrl = imageUrl;
    bookmark.isImageCustom = isCustom;
    await repo.updateBookmark(bookmark);
    ref.invalidate(bookmarksProvider);
    ref.invalidate(unsortedBookmarksProvider);
    if (bookmark.collection.value != null) {
      ref.invalidate(
          collectionBookmarksProvider(bookmark.collection.value!.id));
    }
  }

  Future<void> deleteBookmark(Bookmark bookmark, {int? collectionId}) async {
    await deleteBookmarks([bookmark], collectionId: collectionId);
  }

  Future<void> deleteBookmarks(List<Bookmark> bookmarks, {int? collectionId}) async {
    if (bookmarks.isEmpty) return;
    final repo = ref.read(repositoryProvider);
    final affectedCollectionIds = <int>{};
    if (collectionId != null) {
      affectedCollectionIds.add(collectionId);
    }
    for (final bookmark in bookmarks) {
      if (bookmark.collection.isAttached && !bookmark.collection.isLoaded) {
        try {
          await bookmark.collection.load();
        } catch (_) {}
      }
      final colId = bookmark.collection.value?.id;
      if (colId != null) {
        affectedCollectionIds.add(colId);
      }
    }
    final ids = bookmarks.map((b) => b.id).toList();
    await repo.deleteBookmarks(ids);
    ref.invalidate(bookmarksProvider);
    ref.invalidate(unsortedBookmarksProvider);
    ref.invalidate(collectionsProvider);
    for (final colId in affectedCollectionIds) {
      ref.invalidate(collectionBookmarksProvider(colId));
    }
  }
}

final bookmarkNotifierProvider =
    StateNotifierProvider<BookmarkNotifier, AsyncValue<void>>((ref) {
  return BookmarkNotifier(
    ref,
    metadataFetcher: ref.watch(metadataFetcherProvider),
  );
});

// A notifier to handle adding collections
class CollectionNotifier extends StateNotifier<AsyncValue<void>> {
  final Ref ref;
  CollectionNotifier(this.ref) : super(const AsyncValue.data(null));

  Future<void> addCollection(String name, String colorHex, int iconCode, {int? parentId}) async {
    state = const AsyncValue.loading();
    try {
      final repo = ref.read(repositoryProvider);
      final sanitizedName = BookmarkCollection.sanitizeName(name);
      final collection = BookmarkCollection()
        ..name = sanitizedName
        ..colorHex = colorHex
        ..iconCodePoint = iconCode
        ..iconFontFamily = 'MaterialIcons'
        ..parentId = parentId
        ..createdAt = DateTime.now();

      await repo.addCollection(collection);
      ref.invalidate(collectionsProvider);
      ref.invalidate(allCollectionsProvider);
      ref.invalidate(singleCollectionProvider(collection.id));
      if (parentId != null) {
        ref.invalidate(subCollectionsProvider(parentId));
      }
      state = const AsyncValue.data(null);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> updateCollection(BookmarkCollection collection, String name, String colorHex, int iconCode) async {
    state = const AsyncValue.loading();
    try {
      final repo = ref.read(repositoryProvider);
      collection.name = BookmarkCollection.sanitizeName(name);
      collection.colorHex = colorHex;
      collection.iconCodePoint = iconCode;
      await repo.addCollection(collection); 
      ref.invalidate(collectionsProvider);
      ref.invalidate(allCollectionsProvider);
      ref.invalidate(singleCollectionProvider(collection.id));
      if (collection.parentId != null) {
        ref.invalidate(subCollectionsProvider(collection.parentId!));
      }
      state = const AsyncValue.data(null);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> deleteCollection(BookmarkCollection collection) async {
    state = const AsyncValue.loading();
    try {
      final repo = ref.read(repositoryProvider);
      final parentId = collection.parentId;
      await repo.deleteCollection(collection.id);
      ref.invalidate(collectionsProvider);
      ref.invalidate(allCollectionsProvider);
      ref.invalidate(singleCollectionProvider(collection.id));
      ref.invalidate(unsortedBookmarksProvider);
      ref.invalidate(collectionBookmarksProvider(collection.id));
      ref.invalidate(bookmarksProvider);
      if (parentId != null) {
        ref.invalidate(subCollectionsProvider(parentId));
      }
      ref.invalidate(subCollectionsProvider(collection.id));
      state = const AsyncValue.data(null);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }
}

final collectionNotifierProvider =
    StateNotifierProvider<CollectionNotifier, AsyncValue<void>>((ref) {
  return CollectionNotifier(ref);
});

final thumbnailCacheServiceProvider = Provider<ThumbnailCacheService>((ref) {
  return ThumbnailCacheService.instance;
});

final thumbnailPreloaderProvider = Provider<ThumbnailPreloader>((ref) {
  return ThumbnailPreloader(
    cacheService: ref.watch(thumbnailCacheServiceProvider),
    onStageResolved: BookmarkImage.recordResolvedStage,
  );
});

/// Invalidates all Isar-backed library providers so the UI reloads fresh data
/// when another Flutter engine/activity (e.g. a share-sheet launch) writes to
/// the shared database while this engine is in the background.
void invalidateLibraryProviders(WidgetRef ref) {
  ref.invalidate(collectionsProvider);
  ref.invalidate(allCollectionsProvider);
  ref.invalidate(singleCollectionProvider);
  ref.invalidate(subCollectionsProvider);
  ref.invalidate(bookmarksProvider);
  ref.invalidate(unsortedBookmarksProvider);
  ref.invalidate(collectionBookmarksProvider);
  ref.invalidate(allTagsProvider);
}








