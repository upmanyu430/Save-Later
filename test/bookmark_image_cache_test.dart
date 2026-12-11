import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:save_later/services/thumbnail_cache_service.dart';
import 'package:save_later/ui/widgets/bookmark_image.dart';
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
    tempDir = Directory.systemTemp.createTempSync('bookmark_img_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  testWidgets('BookmarkImage renders cached FileImage immediately without network', (tester) async {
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

    const imageUrl = 'https://example.com/cached.png';
    await tester.runAsync(() => cache.getOrFetch(imageUrl));
    expect(client.requestedUrls, hasLength(1));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 180,
            height: 120,
            child: BookmarkImage(
              url: 'https://example.com/article',
              imageUrl: imageUrl,
              cacheService: cache,
              fallback: const Center(child: Icon(Icons.link)),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    for (var i = 0; i < 15 && find.byIcon(Icons.link).evaluate().isNotEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 250));
    }

    expect(client.requestedUrls, hasLength(1));
    expect(find.byType(Image), findsOneWidget);
    expect(find.byIcon(Icons.link), findsNothing);
  });

  testWidgets('BookmarkImage advances to fallback screenshot when primary fetch fails', (tester) async {
    final client = _FakeHttpClient((uri) async {
      if (uri.toString() == 'https://example.com/broken.png') {
        return http.Response('error', 404);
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
    await tester.runAsync(() => cache.init());

    const pageUrl = 'https://example.com/page-with-broken-og';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 180,
            height: 120,
            child: BookmarkImage(
              url: pageUrl,
              imageUrl: 'https://example.com/broken.png',
              cacheService: cache,
              fallback: const ColoredBox(color: Colors.amber),
            ),
          ),
        ),
      ),
    );

    final fallbackUrl = UrlHelper.fallbackPreviewUrl(pageUrl);
    for (var i = 0;
        i < 15 && cache.getCachedFileSync(fallbackUrl) == null;
        i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }

    await tester.pump();
    expect(cache.getCachedFileSync(fallbackUrl), isNotNull);
    expect(find.byType(Image), findsOneWidget);
  });
}
