import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:save_later/models/bookmark.dart';
import 'package:save_later/services/thumbnail_cache_service.dart';
import 'package:save_later/services/thumbnail_preloader.dart';
import 'package:save_later/utils/url_helper.dart';

final _transparentPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);

class _FakeHttpClient extends http.BaseClient {
  final Future<http.Response> Function(Uri url) handler;
  final List<Uri> requestedUrls = [];

  _FakeHttpClient(this.handler);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requestedUrls.add(request.url);
    final response = await handler(request.url);
    return http.StreamedResponse(
      Stream<List<int>>.value(response.bodyBytes),
      response.statusCode,
      headers: response.headers,
    );
  }
}

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('thumb_cache_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('caches downloaded image and returns it synchronously on next lookup', () async {
    final client = _FakeHttpClient(
      (_) async => http.Response.bytes(
        _transparentPng,
        200,
        headers: {'content-type': 'image/png'},
      ),
    );
    final cache = ThumbnailCacheService(
      httpClient: client,
      cacheDirectoryProvider: () async => tempDir,
    );

    const url = 'https://example.com/thumb.png';
    expect(cache.getCachedFileSync(url), isNull);

    final file = await cache.getOrFetch(url);
    expect(file, isNotNull);
    expect(file!.existsSync(), isTrue);
    expect(client.requestedUrls, hasLength(1));

    final syncHit = cache.getCachedFileSync(url);
    expect(syncHit?.path, file.path);
    expect(client.requestedUrls, hasLength(1));
  });

  test('coalesces concurrent getOrFetch calls for the same URL', () async {
    final gate = Completer<void>();
    final client = _FakeHttpClient((_) async {
      await gate.future;
      return http.Response.bytes(
        _transparentPng,
        200,
        headers: {'content-type': 'image/png'},
      );
    });
    final cache = ThumbnailCacheService(
      httpClient: client,
      cacheDirectoryProvider: () async => tempDir,
    );

    const url = 'https://example.com/coalesce.png';
    final f1 = cache.getOrFetch(url);
    final f2 = cache.getOrFetch(url);
    gate.complete();

    final results = await Future.wait([f1, f2]);
    expect(results[0]?.path, isNotNull);
    expect(results[0]?.path, results[1]?.path);
    expect(client.requestedUrls, hasLength(1));
  });

  test('rejects non-200 and non-image responses', () async {
    final client = _FakeHttpClient((uri) async {
      if (uri.path.contains('notfound')) {
        return http.Response('missing', 404);
      }
      return http.Response('<html></html>', 200, headers: {
        'content-type': 'text/html',
      });
    });
    final cache = ThumbnailCacheService(
      httpClient: client,
      cacheDirectoryProvider: () async => tempDir,
    );

    expect(await cache.getOrFetch('https://example.com/notfound.png'), isNull);
    expect(await cache.getOrFetch('https://example.com/page.html'), isNull);
  });

  test('evicts oldest entry when maxEntries is exceeded', () async {
    final client = _FakeHttpClient(
      (_) async => http.Response.bytes(
        Uint8List.fromList(_transparentPng),
        200,
        headers: {'content-type': 'image/png'},
      ),
    );
    final cache = ThumbnailCacheService(
      httpClient: client,
      cacheDirectoryProvider: () async => tempDir,
      maxEntries: 2,
    );

    await cache.getOrFetch('https://example.com/1.png');
    await cache.getOrFetch('https://example.com/2.png');
    await cache.getOrFetch('https://example.com/3.png');

    expect(cache.getCachedFileSync('https://example.com/1.png'), isNull);
    expect(cache.getCachedFileSync('https://example.com/2.png'), isNotNull);
    expect(cache.getCachedFileSync('https://example.com/3.png'), isNotNull);
  });

  test('ThumbnailPreloader falls back to screenshot URL and records stage 1 on failure', () async {
    final client = _FakeHttpClient((uri) async {
      if (uri.toString() == 'https://cdn.example.com/expired.jpg') {
        return http.Response('forbidden', 403);
      }
      return http.Response.bytes(
        _transparentPng,
        200,
        headers: {'content-type': 'image/png'},
      );
    });
    final cache = ThumbnailCacheService(
      httpClient: client,
      cacheDirectoryProvider: () async => tempDir,
    );
    final recordedStages = <(String, int)>[];
    final preloader = ThumbnailPreloader(
      cacheService: cache,
      maxConcurrent: 2,
      onStageResolved: (url, _, stage) => recordedStages.add((url, stage)),
    );

    final bookmark = Bookmark()
      ..id = 1
      ..url = 'https://example.com/post'
      ..imageUrl = 'https://cdn.example.com/expired.jpg'
      ..createdAt = DateTime.now()
      ..isRead = false;

    await preloader.prewarmBookmarks([bookmark]);
    await Future<void>.delayed(const Duration(milliseconds: 100));

    final fallbackUrl = UrlHelper.fallbackPreviewUrl('https://example.com/post');
    expect(cache.getCachedFileSync(fallbackUrl), isNotNull);
    expect(recordedStages, contains(('https://example.com/post', 1)));
  });
}
