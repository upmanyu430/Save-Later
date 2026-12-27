import 'dart:async';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:metadata_fetch/metadata_fetch.dart';
import 'package:save_later/config/app_config.dart';
import 'package:save_later/models/bookmark.dart';
import 'package:save_later/models/collection.dart';
import 'package:save_later/providers/providers.dart';
import 'package:save_later/repositories/isar_repository.dart';
import 'package:save_later/services/thumbnail_cache_service.dart';
import 'package:save_later/theme/app_theme.dart';
import 'package:save_later/ui/screens/icon_picker_screen.dart';
import 'package:save_later/utils/bookmark_backup_service.dart';
import 'package:save_later/utils/tag_helper.dart';
import 'package:save_later/utils/url_helper.dart';
import 'package:save_later/utils/url_launcher.dart';

class _InMemoryIsarRepository implements IsarRepository {
  final Map<Id, Bookmark> _bookmarks = {};
  int _nextId = 1;

  @override
  late Future<Isar> db = Future.error('No DB in test');

  @override
  Future<Isar> openDB() async => Future.error('No DB in test');

  @override
  Future<List<BookmarkCollection>> getCollections({int? parentId}) async => [];

  @override
  Future<List<BookmarkCollection>> getSubCollections(Id parentId) async => [];

  @override
  Future<BookmarkCollection?> getCollection(Id id) async => null;

  @override
  Future<List<BookmarkCollection>> getAllCollections() async => [];

  @override
  Future<void> addCollection(BookmarkCollection collection) async {}

  @override
  Future<void> deleteCollection(Id collectionId) async {}

  @override
  Future<Bookmark?> getBookmark(Id id) async {
    final existing = _bookmarks[id];
    if (existing == null) return null;
    return Bookmark()
      ..id = existing.id
      ..url = existing.url
      ..title = existing.title
      ..description = existing.description
      ..notes = existing.notes
      ..imageUrl = existing.imageUrl
      ..sourceDomain = existing.sourceDomain
      ..createdAt = existing.createdAt
      ..isRead = existing.isRead
      ..isPinned = existing.isPinned
      ..isTitleCustom = existing.isTitleCustom
      ..isImageCustom = existing.isImageCustom
      ..tags = List<String>.from(existing.tags);
  }

  @override
  Future<List<Bookmark>> getBookmarks() async => _bookmarks.values.toList();

  @override
  Future<List<Bookmark>> getBookmarksByCollection(Id collectionId) async => [];

  @override
  Future<List<Bookmark>> getUnsortedBookmarks() async =>
      _bookmarks.values.toList();

  @override
  Future<void> addBookmark(Bookmark bookmark) async {
    if (bookmark.id == Isar.autoIncrement) {
      bookmark.id = _nextId++;
    }
    _bookmarks[bookmark.id] = bookmark;
  }

  @override
  Future<void> updateBookmark(Bookmark bookmark) async {
    _bookmarks[bookmark.id] = bookmark;
  }

  @override
  Future<void> updateBookmarks(List<Bookmark> bookmarks) async {
    for (final b in bookmarks) {
      if (b.id == Isar.autoIncrement) {
        b.id = _nextId++;
      }
      _bookmarks[b.id] = b;
    }
  }

  @override
  Future<void> deleteBookmark(Id id) async {
    _bookmarks.remove(id);
  }

  @override
  Future<void> deleteBookmarks(List<Id> ids) async {
    for (final id in ids) {
      _bookmarks.remove(id);
    }
  }
}

class _DelayedMetadataFetcher extends MetadataFetcher {
  final Completer<Metadata?> completer;

  _DelayedMetadataFetcher(this.completer);

  @override
  Future<String> resolveFinalUrl(
    String url, {
    Duration timeout = const Duration(seconds: 4),
    MetadataCancelToken? cancelToken,
  }) async =>
      url;

  @override
  Future<Metadata?> fetchMetadata(
    String url, {
    Duration timeout = const Duration(seconds: 8),
    MetadataCancelToken? cancelToken,
  }) =>
      completer.future;
}

void main() {
  group('Code review regression tests', () {
    test('AppConfig returns safe defaults when dotenv is not initialized', () {
      expect(AppConfig.appName, 'Save Later');
      expect(AppConfig.supportEmail, isNotEmpty);
      expect(AppConfig.githubRepo, isNotEmpty);
    });

    test('openUrl rejects non-allowlisted URI schemes', () async {
      expect(await openUrl('javascript:alert(1)'), isFalse);
      expect(await openUrl('file:///etc/passwd'), isFalse);
      expect(await openUrl('data:text/html,<script>alert(1)</script>'), isFalse);
    });

    test('UrlHelper.resolveImageUrl rejects non-HTTP(S) schemes', () {
      expect(
        UrlHelper.resolveImageUrl('javascript:alert(1)', 'https://example.com'),
        isNull,
      );
      expect(
        UrlHelper.resolveImageUrl('data:image/png;base64,AAA', 'https://example.com'),
        isNull,
      );
      expect(
        UrlHelper.resolveImageUrl('file:///tmp/x.png', 'https://example.com'),
        isNull,
      );
      expect(
        UrlHelper.resolveImageUrl('/img/logo.png', 'https://example.com/page'),
        'https://example.com/img/logo.png',
      );
    });

    test('UrlHelper.extractUrl strips trailing > and supports punycode TLDs', () {
      expect(
        UrlHelper.extractUrl('<https://example.com/path>'),
        'https://example.com/path',
      );
      expect(
        UrlHelper.extractUrl('example.xn--p1ai/test'),
        'https://example.xn--p1ai/test',
      );
    });

    test('TagHelper.normalize preserves C# vs C and strips leading #', () {
      expect(TagHelper.isDuplicate('C#', ['C']), isFalse);
      expect(TagHelper.normalize('#Flutter'), 'flutter');
      expect(TagHelper.normalize('C#'), 'c#');
    });

    test('ThumbnailCacheService.cacheKeyForUrl always produces 16 hex chars', () {
      final urls = [
        'https://example.com',
        'https://example.com/1',
        'https://example.com/2',
        'https://flutter.dev/docs',
        'https://github.com/upmanyu430/Save-Later',
      ];
      for (final url in urls) {
        final key = ThumbnailCacheService.cacheKeyForUrl(url);
        expect(key, matches(RegExp(r'^[0-9a-f]{16}$')));
      }
    });

    test('BookmarkNotifier._fetchMetadataAndUpdate does not resurrect deleted bookmarks', () async {
      final repo = _InMemoryIsarRepository();
      final completer = Completer<Metadata?>();
      final container = ProviderContainer(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          metadataFetcherProvider.overrideWithValue(_DelayedMetadataFetcher(completer)),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(bookmarkNotifierProvider.notifier);
      await notifier.quickSave('https://example.com');
      final saved = (await repo.getBookmarks()).single;

      // Delete before metadata resolves
      await notifier.deleteBookmark(saved);
      expect(await repo.getBookmark(saved.id), isNull);

      final meta = Metadata()
        ..title = 'Example Domain'
        ..description = 'Desc';
      completer.complete(meta);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(await repo.getBookmark(saved.id), isNull);
    });

    test('BookmarkNotifier._fetchMetadataAndUpdate preserves custom title edits', () async {
      final repo = _InMemoryIsarRepository();
      final completer = Completer<Metadata?>();
      final container = ProviderContainer(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          metadataFetcherProvider.overrideWithValue(_DelayedMetadataFetcher(completer)),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(bookmarkNotifierProvider.notifier);
      await notifier.quickSave('https://example.com');
      final saved = (await repo.getBookmarks()).single;

      // User edits title while metadata is still fetching
      await notifier.updateTitle(saved, 'My Custom Title');

      final meta = Metadata()
        ..title = 'Fetched Title'
        ..description = 'Fetched Desc';
      completer.complete(meta);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final updated = await repo.getBookmark(saved.id);
      expect(updated, isNotNull);
      expect(updated!.title, 'My Custom Title');
      expect(updated.description, 'Fetched Desc');
    });

    test('BookmarkBackupService rejects ZIP entries exceeding 50 MB uncompressed limit', () {
      final oversized = Uint8List(51 * 1024 * 1024);
      final archive = Archive()
        ..addFile(ArchiveFile('backup.json', oversized.length, oversized));
      final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive));

      expect(
        () => BookmarkBackupService.parseBackupBytes(
          bytes: zipBytes,
          fileName: 'oversized.zip',
        ),
        throwsA(isA<FormatException>()),
      );
    });

    testWidgets('IconPickerScreen selected icon uses onAccent when isWhiteIconColor is false in dark mode', (tester) async {
      const transparentHex = '00000000';
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [Locale('en', '')],
          home: IconPickerScreen(
            currentIconCode: Icons.folder_outlined.codePoint,
            selectedColorHex: transparentHex,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final gridIcons = find.descendant(
        of: find.byType(GridView),
        matching: find.byType(Icon),
      );
      expect(gridIcons, findsWidgets);
      final selectedIcon = tester
          .widgetList<Icon>(gridIcons)
          .firstWhere((i) => i.icon?.codePoint == Icons.folder_outlined.codePoint);
      expect(selectedIcon.color, AppColors.dark.onAccent);
    });
  });
}
