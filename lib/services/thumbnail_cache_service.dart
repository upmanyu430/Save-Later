import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Persistent disk cache and request coalescer for bookmark thumbnail images.
///
/// Stores downloaded image bytes in `<cacheDir>/bookmark_thumbnails/` keyed by
/// a deterministic 64-bit FNV-1a hash of the URL, maintains an in-memory index
/// for synchronous lookup during widget builds, and coalesces concurrent
/// fetches for the same URL.
class ThumbnailCacheService {
  ThumbnailCacheService({
    http.Client? httpClient,
    Future<Directory> Function()? cacheDirectoryProvider,
    this.maxEntries = 500,
    this.maxTotalBytes = 80 * 1024 * 1024,
  })  : _httpClient = httpClient ?? http.Client(),
        _ownsHttpClient = httpClient == null,
        _cacheDirectoryProvider = cacheDirectoryProvider ?? getTemporaryDirectory;

  static final ThumbnailCacheService instance = ThumbnailCacheService();
  static const int _maxThumbnailBytes = 10 * 1024 * 1024;

  final http.Client _httpClient;
  final bool _ownsHttpClient;
  final Future<Directory> Function() _cacheDirectoryProvider;
  final int maxEntries;
  final int maxTotalBytes;

  void dispose() {
    if (_ownsHttpClient) {
      _httpClient.close();
    }
  }

  final LinkedHashMap<String, _CacheEntry> _index =
      LinkedHashMap<String, _CacheEntry>();
  final Map<String, Future<File?>> _inFlight = <String, Future<File?>>{};

  Directory? _cacheDir;
  Future<void>? _initFuture;
  bool _unavailable = false;
  int _totalBytes = 0;

  bool get isInitialized => _cacheDir != null;

  /// Computes a deterministic 16-character hex key for [url] using 64-bit FNV-1a.
  static String cacheKeyForUrl(String url) {
    const int fnvOffsetBasis = 0xcbf29ce484222325;
    const int fnvPrime = 0x100000001b3;
    var hash = fnvOffsetBasis;
    final bytes = utf8.encode(url);
    for (final byte in bytes) {
      hash ^= byte;
      hash = (hash * fnvPrime) & 0xFFFFFFFFFFFFFFFF;
    }
    final high = ((hash >> 32) & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');
    final low = (hash & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');
    return '$high$low';
  }

  /// Initializes the cache directory and loads existing entries into memory.
  /// Safe to call multiple times; subsequent calls await the same future.
  Future<void> init() {
    if (_unavailable) return Future.value();
    return _initFuture ??= _initInternal();
  }

  Future<void> _initInternal() async {
    try {
      final baseDir = await _cacheDirectoryProvider();
      final dir = Directory('${baseDir.path}/bookmark_thumbnails');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _cacheDir = dir;

      final entities = await dir.list(followLinks: false).toList();
      final entries = <(_CacheEntry, DateTime)>[];
      var totalBytes = 0;

      for (final entity in entities) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.isNotEmpty
            ? entity.uri.pathSegments.last
            : '';
        if (name.endsWith('.tmp')) {
          try {
            await entity.delete();
          } catch (_) {}
          continue;
        }
        if (!name.endsWith('.img')) continue;
        final stat = await entity.stat();
        if (stat.size <= 0) {
          try {
            await entity.delete();
          } catch (_) {}
          continue;
        }
        totalBytes += stat.size;
        entries.add((_CacheEntry(file: entity, size: stat.size), stat.modified));
      }

      // Oldest modified first so LRU eviction removes stale entries first.
      entries.sort((a, b) => a.$2.compareTo(b.$2));
      _index.clear();
      for (final item in entries) {
        final file = item.$1.file;
        final name = file.uri.pathSegments.last;
        final key = name.substring(0, name.length - 4);
        _index[key] = item.$1;
      }
      _totalBytes = totalBytes;
      await _evictIfNeeded();
    } catch (e) {
      debugPrint('ThumbnailCacheService unavailable: $e');
      _unavailable = true;
    }
  }

  /// Returns the cached [File] synchronously if it is already indexed on disk.
  File? getCachedFileSync(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty || _unavailable) return null;
    final key = cacheKeyForUrl(trimmed);
    final entry = _index.remove(key);
    if (entry == null) return null;
    if (!entry.file.existsSync()) {
      _totalBytes = (_totalBytes - entry.size).clamp(0, maxTotalBytes * 2);
      return null;
    }
    _index[key] = entry;
    return entry.file;
  }

  /// Removes a stale cache entry (e.g. if a cached file was deleted externally).
  void evictKeyForUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return;
    final key = cacheKeyForUrl(trimmed);
    final entry = _index.remove(key);
    if (entry != null) {
      _totalBytes = (_totalBytes - entry.size).clamp(0, maxTotalBytes * 2);
    }
  }

  /// Returns a cached file for [url], or downloads and caches it if missing.
  /// Concurrent calls for the same [url] share a single network request.
  Future<File?> getOrFetch(
    String url, {
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return null;

    await init();
    if (_unavailable || _cacheDir == null) return null;

    final cached = getCachedFileSync(trimmed);
    if (cached != null) return cached;

    final existing = _inFlight[trimmed];
    if (existing != null) return existing;

    final future = _fetchAndStore(trimmed, timeout: timeout);
    _inFlight[trimmed] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(trimmed);
    }
  }

  Future<File?> _fetchAndStore(
    String url, {
    required Duration timeout,
  }) async {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return null;
    }

    try {
      final request = http.Request('GET', uri);
      final streamedResponse = await _httpClient.send(request).timeout(timeout);
      if (streamedResponse.statusCode != 200) {
        return null;
      }

      final declaredLength = streamedResponse.contentLength;
      if (declaredLength != null && declaredLength > _maxThumbnailBytes) {
        return null;
      }

      final contentType =
          streamedResponse.headers['content-type']?.toLowerCase() ?? '';
      if (contentType.isNotEmpty &&
          !contentType.startsWith('image/') &&
          !contentType.contains('octet-stream')) {
        return null;
      }

      final builder = BytesBuilder(copy: false);
      await for (final chunk in streamedResponse.stream.timeout(timeout)) {
        if (builder.length + chunk.length > _maxThumbnailBytes) {
          return null;
        }
        builder.add(chunk);
      }
      final bodyBytes = builder.takeBytes();
      if (bodyBytes.isEmpty) {
        return null;
      }

      // thum.io returns an animated GIF gray spinner placeholder while a
      // screenshot is still rendering. Never cache or display it.
      if (uri.host.toLowerCase().contains('thum.io') &&
          (contentType.contains('gif') || _isGifBytes(bodyBytes))) {
        return null;
      }

      final dir = _cacheDir;
      if (dir == null) return null;

      final key = cacheKeyForUrl(url);
      final targetFile = File('${dir.path}/$key.img');
      final tmpFile = File('${dir.path}/$key.tmp');
      await tmpFile.writeAsBytes(bodyBytes, flush: false);
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      final savedFile = await tmpFile.rename(targetFile.path);

      final size = bodyBytes.length;
      final previous = _index.remove(key);
      if (previous != null) {
        _totalBytes = (_totalBytes - previous.size).clamp(0, maxTotalBytes * 2);
      }
      _index[key] = _CacheEntry(file: savedFile, size: size);
      _totalBytes += size;
      await _evictIfNeeded();

      return savedFile;
    } catch (_) {
      return null;
    }
  }

  static bool _isGifBytes(List<int> bytes) {
    if (bytes.length < 6) return false;
    // 'GIF87a' or 'GIF89a'
    return bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x38 &&
        (bytes[4] == 0x37 || bytes[4] == 0x39) &&
        bytes[5] == 0x61;
  }

  Future<void> _evictIfNeeded() async {
    while (_index.isNotEmpty &&
        (_index.length > maxEntries || _totalBytes > maxTotalBytes)) {
      final oldestKey = _index.keys.first;
      final oldest = _index.remove(oldestKey);
      if (oldest == null) break;
      _totalBytes = (_totalBytes - oldest.size).clamp(0, maxTotalBytes * 2);
      try {
        if (await oldest.file.exists()) {
          await oldest.file.delete();
        }
      } catch (_) {}
    }
  }
}

class _CacheEntry {
  final File file;
  final int size;

  const _CacheEntry({required this.file, required this.size});
}
