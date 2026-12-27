import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../models/bookmark.dart';
import '../ui/widgets/bookmark_image.dart';
import '../utils/url_helper.dart';
import 'thumbnail_cache_service.dart';

typedef StageResolvedCallback = void Function(
  String url,
  String? imageUrl,
  int stage,
);

/// Coordinates background thumbnail preloading on startup and prioritizes
/// visible collection thumbnails when a folder is opened.
class ThumbnailPreloader {
  ThumbnailPreloader({
    ThumbnailCacheService? cacheService,
    this.maxConcurrent = 4,
    this.onStageResolved,
  }) : _cache = cacheService ?? ThumbnailCacheService.instance;

  final ThumbnailCacheService _cache;
  final int maxConcurrent;
  final StageResolvedCallback? onStageResolved;

  final ListQueue<_PreloadTarget> _queue = ListQueue<_PreloadTarget>();
  final Set<String> _queuedOrDoneKeys = <String>{};
  int _activeWorkers = 0;

  static String _targetKey(Bookmark bookmark) =>
      '${bookmark.url}|${bookmark.imageUrl ?? ''}';

  /// Enqueues all [bookmarks] for background disk caching, prioritizing unread
  /// bookmarks first so newly saved items appear immediately.
  Future<void> prewarmBookmarks(List<Bookmark> bookmarks) async {
    if (bookmarks.isEmpty) return;
    await _cache.init();

    // Unread bookmarks first, preserving existing order within each group.
    final ordered = <Bookmark>[
      ...bookmarks.where((b) => !b.isRead),
      ...bookmarks.where((b) => b.isRead),
    ];

    for (final bookmark in ordered) {
      final key = _targetKey(bookmark);
      if (_queuedOrDoneKeys.contains(key)) continue;

      final primaryUrl =
          UrlHelper.resolveImageUrl(bookmark.imageUrl, bookmark.url);
      if (primaryUrl != null && _cache.getCachedFileSync(primaryUrl) != null) {
        _queuedOrDoneKeys.add(key);
        onStageResolved?.call(bookmark.url, bookmark.imageUrl, 0);
        continue;
      }

      final fallbackUrl = UrlHelper.fallbackPreviewUrl(bookmark.url);
      if (_cache.getCachedFileSync(fallbackUrl) != null) {
        _queuedOrDoneKeys.add(key);
        onStageResolved?.call(bookmark.url, bookmark.imageUrl, 1);
        continue;
      }

      _queuedOrDoneKeys.add(key);
      _queue.addLast(_PreloadTarget(
        url: bookmark.url,
        imageUrl: bookmark.imageUrl,
        primaryUrl: primaryUrl,
        fallbackUrl: fallbackUrl,
      ));
    }

    _pumpQueue();
  }

  /// Moves any uncached [bookmarks] in the currently opened folder to the front
  /// of the download queue and warms Flutter's in-memory [ImageCache] for
  /// already-cached files when [context] is mounted.
  Future<void> prioritizeBookmarks(
    List<Bookmark> bookmarks, {
    BuildContext? context,
  }) async {
    if (bookmarks.isEmpty) return;
    await _cache.init();

    final gridCacheWidth = (context != null && context.mounted)
        ? BookmarkImage.resolveGridCacheWidth(context)
        : null;

    final toFront = <_PreloadTarget>[];
    for (final bookmark in bookmarks) {
      final primaryUrl =
          UrlHelper.resolveImageUrl(bookmark.imageUrl, bookmark.url);
      final fallbackUrl = UrlHelper.fallbackPreviewUrl(bookmark.url);

      File? cachedFile;
      if (primaryUrl != null) {
        cachedFile = _cache.getCachedFileSync(primaryUrl);
        if (cachedFile != null) {
          onStageResolved?.call(bookmark.url, bookmark.imageUrl, 0);
        }
      }
      if (cachedFile == null) {
        cachedFile = _cache.getCachedFileSync(fallbackUrl);
        if (cachedFile != null) {
          onStageResolved?.call(bookmark.url, bookmark.imageUrl, 1);
        }
      }

      if (cachedFile != null) {
        if (context != null && context.mounted) {
          final provider = ResizeImage.resizeIfNeeded(
            gridCacheWidth,
            null,
            FileImage(cachedFile),
          );
          unawaited(precacheImage(provider, context).catchError((_) {}));
        }
        continue;
      }

      final key = _targetKey(bookmark);
      _queue.removeWhere((t) => '${t.url}|${t.imageUrl ?? ''}' == key);
      _queuedOrDoneKeys.add(key);
      toFront.add(_PreloadTarget(
        url: bookmark.url,
        imageUrl: bookmark.imageUrl,
        primaryUrl: primaryUrl,
        fallbackUrl: fallbackUrl,
      ));
    }

    for (final target in toFront.reversed) {
      _queue.addFirst(target);
    }

    _pumpQueue();
  }

  void _pumpQueue() {
    while (_activeWorkers < maxConcurrent && _queue.isNotEmpty) {
      final target = _queue.removeFirst();
      _activeWorkers++;
      _processTarget(target).whenComplete(() {
        _activeWorkers--;
        _pumpQueue();
      });
    }
  }

  Future<void> _processTarget(_PreloadTarget target) async {
    final primaryUrl = target.primaryUrl;
    if (primaryUrl != null && primaryUrl.trim().isNotEmpty) {
      final file = await _cache.getOrFetch(primaryUrl);
      if (file != null) {
        onStageResolved?.call(target.url, target.imageUrl, 0);
        return;
      }
    }

    if (target.fallbackUrl.trim().isNotEmpty) {
      final fallbackFile = await _cache.getOrFetch(target.fallbackUrl);
      if (fallbackFile != null) {
        onStageResolved?.call(target.url, target.imageUrl, 1);
        return;
      }
    }

    // Allow future prewarm calls to retry if both primary and fallback failed
    // (e.g. device was temporarily offline).
    _queuedOrDoneKeys.remove('${target.url}|${target.imageUrl ?? ''}');
  }
}

class _PreloadTarget {
  final String url;
  final String? imageUrl;
  final String? primaryUrl;
  final String fallbackUrl;

  const _PreloadTarget({
    required this.url,
    required this.imageUrl,
    required this.primaryUrl,
    required this.fallbackUrl,
  });
}
