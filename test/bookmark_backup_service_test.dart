import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:save_later/models/bookmark.dart';
import 'package:save_later/models/collection.dart';
import 'package:save_later/providers/app_settings_provider.dart';
import 'package:save_later/providers/providers.dart';
import 'package:save_later/repositories/isar_repository.dart';
import 'package:save_later/theme/app_theme.dart';
import 'package:save_later/ui/widgets/backup_restore_modal.dart';
import 'package:save_later/utils/bookmark_backup_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InMemoryFakeRepository extends Fake
    implements IsarRepository, LibraryReplaceTarget {
  final List<BookmarkCollection> collections = [];
  final List<Bookmark> bookmarks = [];
  int _nextCollectionId = 1;
  int _nextBookmarkId = 1;

  @override
  Future<List<BookmarkCollection>> getCollections({int? parentId}) async {
    if (parentId != null) {
      return collections.where((c) => c.parentId == parentId).toList();
    }
    return collections.where((c) => c.parentId == null).toList();
  }

  @override
  Future<List<BookmarkCollection>> getAllCollections() async =>
      List<BookmarkCollection>.from(collections);

  @override
  Future<List<Bookmark>> getBookmarks() async => List<Bookmark>.from(bookmarks);

  @override
  Future<void> addCollection(BookmarkCollection collection) async {
    if (collection.id == Isar.autoIncrement) {
      collection.id = _nextCollectionId++;
    }
    collections.add(collection);
  }

  @override
  Future<void> addBookmark(Bookmark bookmark) async {
    if (bookmark.id == Isar.autoIncrement) {
      bookmark.id = _nextBookmarkId++;
    }
    bookmarks.add(bookmark);
  }

  @override
  Future<void> updateBookmarks(List<Bookmark> items) async {
    for (final b in items) {
      await addBookmark(b);
    }
  }

  @override
  Future<void> replaceLibraryData({
    required List<BookmarkCollection> collections,
    required List<Bookmark> bookmarks,
  }) async {
    this.collections.clear();
    this.bookmarks.clear();
    _nextCollectionId = 1;
    _nextBookmarkId = 1;

    final idRemap = <int, int>{};
    final originalIds = <BookmarkCollection, int>{
      for (final c in collections) c: c.id,
    };
    final originalParents = <BookmarkCollection, int?>{
      for (final c in collections) c: c.parentId,
    };

    for (final col in collections) {
      final oldId = originalIds[col] ?? Isar.autoIncrement;
      final oldParent = originalParents[col];
      col.id = _nextCollectionId++;
      col.parentId = oldParent != null ? idRemap[oldParent] : null;
      if (oldId != Isar.autoIncrement) {
        idRemap[oldId] = col.id;
      }
      this.collections.add(col);
    }

    for (final b in bookmarks) {
      b.id = _nextBookmarkId++;
      this.bookmarks.add(b);
    }
  }
}

Widget _buildModalHarness({
  required _InMemoryFakeRepository repo,
  AppSettingsNotifier? settingsNotifier,
  BackupFilePicker? pickFile,
  BackupExportHandler? exportFile,
}) {
  return ProviderScope(
    overrides: [
      repositoryProvider.overrideWithValue(repo),
      if (settingsNotifier != null)
        appSettingsProvider.overrideWith((_) => settingsNotifier),
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => BackupRestoreModal.show(
                context,
                pickFile: pickFile,
                exportFile: exportFile,
              ),
              child: const Text('Open Backup Modal'),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('BookmarkBackupService - CSV', () {
    test('generateBookmarksCsv and parseCsv round-trip RFC 4180 edge cases', () {
      final rootCol = BookmarkCollection()
        ..id = 1
        ..name = 'Work'
        ..colorHex = 'FFD166'
        ..iconCodePoint = Icons.work.codePoint
        ..iconFontFamily = kStoredIconFontFamily;

      final childCol = BookmarkCollection()
        ..id = 2
        ..name = 'Design, UI'
        ..colorHex = '3AC19F'
        ..iconCodePoint = Icons.palette.codePoint
        ..iconFontFamily = kStoredIconFontFamily
        ..parentId = 1;

      final b1 = Bookmark()
        ..id = 1
        ..url = 'https://example.com/guide'
        ..title = 'Line 1\nLine "2", Quoted'
        ..description = 'Helpful "quote" description'
        ..notes = 'Read\nsecond chapter'
        ..tags = ['ui', 'design']
        ..isRead = true
        ..isPinned = true
        ..imageUrl = 'https://example.com/cover.png'
        ..createdAt = DateTime.utc(2026, 5, 1, 10, 30);
      b1.collection.value = childCol;

      final csv = BookmarkBackupService.generateBookmarksCsv(
        collections: [rootCol, childCol],
        bookmarks: [b1],
      );

      final parsed = BookmarkBackupService.parseCsv('\uFEFF$csv');
      expect(parsed.length, 1);
      final entry = parsed.first;
      expect(entry.url, 'https://example.com/guide');
      expect(entry.title, 'Line 1\nLine "2", Quoted');
      expect(entry.description, 'Helpful "quote" description');
      expect(entry.notes, 'Read\nsecond chapter');
      expect(entry.tags, ['ui', 'design']);
      expect(entry.isRead, isTrue);
      expect(entry.isPinned, isTrue);
      expect(entry.imageUrl, 'https://example.com/cover.png');
      expect(entry.folderPath, ['Work', 'Design, UI']);
    });

    test('parseCsv handles flexible third-party headers and semicolon delimiter', () {
      const semicolonCsv =
          'Link;Name;Folder;Labels;Favorite\n'
          'https://flutter.dev;Flutter Docs;Dev > Mobile;flutter,dart;yes\n'
          'javascript:alert(1);Bad;Other;;no\n';

      final parsed = BookmarkBackupService.parseCsv(semicolonCsv);
      expect(parsed.length, 1);
      expect(parsed.first.url, 'https://flutter.dev');
      expect(parsed.first.title, 'Flutter Docs');
      expect(parsed.first.folderPath, ['Dev', 'Mobile']);
      expect(parsed.first.tags, ['flutter', 'dart']);
      expect(parsed.first.isPinned, isTrue);
    });
  });

  group('BookmarkBackupService - JSON & ZIP', () {
    test('parseJson supports Chrome Bookmarks, Firefox JSON, and generic arrays', () {
      const chromeJson = '''
{
  "roots": {
    "bookmark_bar": {
      "name": "Bookmarks bar",
      "type": "folder",
      "children": [
        {
          "name": "Engineering",
          "type": "folder",
          "children": [
            {"name": "Dart", "type": "url", "url": "https://dart.dev", "date_added": "13350000000000000"}
          ]
        }
      ]
    }
  }
}
''';
      final chromeEntries = BookmarkBackupService.parseJson(chromeJson);
      expect(chromeEntries.length, 1);
      expect(chromeEntries.first.url, 'https://dart.dev');
      expect(chromeEntries.first.folderPath, ['Bookmarks bar', 'Engineering']);

      const firefoxJson = '''
{
  "title": "",
  "children": [
    {
      "title": "Reading List",
      "typeCode": 2,
      "children": [
        {
          "title": "Pub.dev",
          "uri": "https://pub.dev",
          "tags": "packages,dart",
          "dateAdded": 1700000000000000
        }
      ]
    }
  ]
}
''';
      final firefoxEntries = BookmarkBackupService.parseJson(firefoxJson);
      expect(firefoxEntries.length, 1);
      expect(firefoxEntries.first.url, 'https://pub.dev');
      expect(firefoxEntries.first.folderPath, ['Reading List']);
      expect(firefoxEntries.first.tags, ['packages', 'dart']);

      const genericJson = '''
[
  {"url": "https://save-later.app", "title": "Save Later", "folder": "Tools/Productivity", "tags": ["app"]}
]
''';
      final genericEntries = BookmarkBackupService.parseJson(genericJson);
      expect(genericEntries.length, 1);
      expect(genericEntries.first.folderPath, ['Tools', 'Productivity']);
    });

    test('generateBackupZipBytes includes backup.json, bookmarks.html, bookmarks.csv and restores Replace vs Merge', () async {
      final parentCol = BookmarkCollection()
        ..id = 10
        ..name = 'Research'
        ..colorHex = '4A90E2'
        ..iconCodePoint = Icons.science.codePoint
        ..iconFontFamily = kStoredIconFontFamily
        ..createdAt = DateTime.utc(2026, 1, 10);

      final childCol = BookmarkCollection()
        ..id = 11
        ..name = 'Papers'
        ..colorHex = 'B19CD9'
        ..iconCodePoint = Icons.article.codePoint
        ..iconFontFamily = kStoredIconFontFamily
        ..parentId = 10
        ..createdAt = DateTime.utc(2026, 1, 11);

      final bookmark = Bookmark()
        ..id = 5
        ..url = 'https://arxiv.org/abs/2501.00001'
        ..title = 'Paper Title'
        ..notes = 'Must read'
        ..tags = ['ai', 'research']
        ..isPinned = true
        ..createdAt = DateTime.utc(2026, 2, 1);
      bookmark.collection.value = childCol;

      const settings = AppSettingsState(
        isLoaded: true,
        hapticFeedback: false,
        darkMode: true,
        languageCode: 'de',
        customHomeHeadline: 'Research Hub',
        newSaveReminders: false,
      );

      final zipBytes = BookmarkBackupService.generateBackupZipBytes(
        collections: [parentCol, childCol],
        bookmarks: [bookmark],
        settings: settings,
      );

      final decodedArchive = ZipDecoder().decodeBytes(zipBytes);
      expect(
        decodedArchive.files.map((f) => f.name),
        containsAll(['backup.json', 'bookmarks.html', 'bookmarks.csv']),
      );

      final parsedPackage = BookmarkBackupService.parseBackupBytes(
        bytes: zipBytes,
        fileName: 'save_later_backup.zip',
      );
      expect(parsedPackage.isFullBackup, isTrue);
      expect(parsedPackage.collectionCount, 2);
      expect(parsedPackage.bookmarkCount, 1);

      // Test REPLACE mode clears old library and restores exact hierarchy & settings.
      final targetRepo = _InMemoryFakeRepository();
      await targetRepo.addCollection(
        BookmarkCollection()
          ..name = 'Old Collection'
          ..colorHex = 'FFD166'
          ..iconCodePoint = Icons.folder.codePoint
          ..iconFontFamily = kStoredIconFontFamily,
      );
      await targetRepo.addBookmark(
        Bookmark()
          ..url = 'https://old.example.com'
          ..title = 'Old Item',
      );

      final notifier = AppSettingsNotifier(autoLoad: false);
      final replaceResult = await BookmarkBackupService.restoreBackup(
        package: parsedPackage,
        mode: BackupRestoreMode.replace,
        repository: targetRepo,
        settingsNotifier: notifier,
      );

      expect(replaceResult.bookmarksRestored, 1);
      expect(replaceResult.collectionsRestored, 2);
      expect(replaceResult.settingsRestored, isTrue);
      expect(targetRepo.collections.map((c) => c.name), ['Research', 'Papers']);
      expect(targetRepo.collections[1].parentId, targetRepo.collections[0].id);
      expect(targetRepo.collections[1].colorHex, 'B19CD9');
      expect(targetRepo.bookmarks.single.url, 'https://arxiv.org/abs/2501.00001');
      expect(targetRepo.bookmarks.single.collection.value?.name, 'Papers');
      expect(notifier.state.darkMode, isTrue);
      expect(notifier.state.customHomeHeadline, 'Research Hub');

      // Test MERGE mode preserves existing items and skips duplicate URLs.
      await targetRepo.addBookmark(
        Bookmark()
          ..url = 'https://extra.example.com'
          ..title = 'Extra Local',
      );
      final mergeResult = await BookmarkBackupService.restoreBackup(
        package: parsedPackage,
        mode: BackupRestoreMode.merge,
        repository: targetRepo,
      );
      expect(mergeResult.bookmarksRestored, 0);
      expect(mergeResult.bookmarksSkipped, 1);
      expect(targetRepo.bookmarks.length, 2);
    });

    test('parseBackupBytes rejects malformed ZIP and invalid JSON without touching DB', () {
      expect(
        () => BookmarkBackupService.parseBackupBytes(
          bytes: Uint8List.fromList(utf8.encode('not a valid zip file')),
          fileName: 'corrupt.zip',
        ),
        throwsA(isA<FormatException>()),
      );

      expect(
        () => BookmarkBackupService.parseBackupBytes(
          bytes: Uint8List.fromList(utf8.encode('{"unrelated": true}')),
          fileName: 'wrong.json',
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('BackupRestoreModal widget flows', () {
    testWidgets('exports CSV, imports CSV, and restores ZIP via Replace confirmation', (tester) async {
      final repo = _InMemoryFakeRepository();
      final exportedFiles = <({String name, Uint8List bytes})>[];
      const csvInput = 'title,url,collection,tags\n'
          'Imported CSV Link,https://csv.example.com,Docs/Guides,"tag1, tag2"\n';

      // 1. Export format picker opens and exports CSV
      await tester.pumpWidget(
        _buildModalHarness(
          repo: repo,
          exportFile: (name, bytes, mime, subject) async {
            exportedFiles.add((name: name, bytes: bytes));
          },
        ),
      );
      await tester.tap(find.text('Open Backup Modal'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Export / Create Backup'));
      await tester.pumpAndSettle();
      expect(find.text('Backup Archive (.zip)'), findsOneWidget);
      expect(find.text('Full Backup (.json)'), findsOneWidget);
      expect(find.text('Browser Bookmarks (.html)'), findsOneWidget);
      expect(find.text('Spreadsheet (.csv)'), findsOneWidget);

      final csvFinder = find.text('Spreadsheet (.csv)');
      await tester.ensureVisible(csvFinder);
      await tester.tap(csvFinder);
      await tester.pumpAndSettle();
      expect(exportedFiles.length, 1);
      expect(exportedFiles.single.name, endsWith('.csv'));
      expect(find.text('Bookmarks exported successfully!'), findsOneWidget);
      // Dismiss success dialog
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      // 2. CSV Import merges collections & links
      await tester.pumpWidget(
        _buildModalHarness(
          repo: repo,
          pickFile: (exts) async => PickedBackupFile(
            name: 'links.csv',
            bytes: Uint8List.fromList(utf8.encode(csvInput)),
          ),
        ),
      );
      await tester.tap(find.text('Open Backup Modal'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Import Bookmarks (CSV, HTML, JSON)'));
      await tester.pumpAndSettle();
      expect(repo.bookmarks.length, 1);
      expect(repo.bookmarks.single.url, 'https://csv.example.com');
      expect(repo.collections.map((c) => c.name), ['Docs', 'Guides']);

      // 3. ZIP Restore prompts Replace vs Merge and replaces library
      final backedUpCol = BookmarkCollection()
        ..id = 99
        ..name = 'Restored Archive'
        ..colorHex = '3AC19F'
        ..iconCodePoint = Icons.archive.codePoint
        ..iconFontFamily = kStoredIconFontFamily;
      final backedUpBookmark = Bookmark()
        ..id = 88
        ..url = 'https://restored.example.com'
        ..title = 'Restored Link';
      backedUpBookmark.collection.value = backedUpCol;

      final backupZip = BookmarkBackupService.generateBackupZipBytes(
        collections: [backedUpCol],
        bookmarks: [backedUpBookmark],
      );

      await tester.pumpWidget(
        _buildModalHarness(
          repo: repo,
          pickFile: (exts) async => PickedBackupFile(
            name: 'backup.zip',
            bytes: backupZip,
          ),
        ),
      );
      await tester.tap(find.text('Open Backup Modal'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Restore From Backup (.zip, .json)'));
      await tester.pumpAndSettle();

      expect(find.text('Restore Backup'), findsOneWidget);
      await tester.tap(find.text('Replace Current Library'));
      await tester.pumpAndSettle();

      expect(repo.bookmarks.length, 1);
      expect(repo.bookmarks.single.url, 'https://restored.example.com');
      expect(repo.collections.map((c) => c.name), ['Restored Archive']);

      expect(find.text('Library restored successfully!'), findsOneWidget);
      expect(
        find.text('Library restored: 1 bookmarks & 1 collections.'),
        findsOneWidget,
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    });

    testWidgets('shows invalid backup error without wiping DB when corrupt ZIP selected', (tester) async {
      final repo = _InMemoryFakeRepository();
      await repo.addBookmark(
        Bookmark()
          ..url = 'https://keep-me.example.com'
          ..title = 'Keep Me',
      );

      await tester.pumpWidget(
        _buildModalHarness(
          repo: repo,
          pickFile: (exts) async => PickedBackupFile(
            name: 'broken.zip',
            bytes: Uint8List.fromList([1, 2, 3, 4]),
          ),
        ),
      );
      await tester.tap(find.text('Open Backup Modal'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Restore From Backup (.zip, .json)'));
      await tester.pumpAndSettle();

      expect(
        find.text('Selected file is not a valid backup or contains no bookmarks.'),
        findsOneWidget,
      );
      expect(repo.bookmarks.length, 1);
      expect(repo.bookmarks.single.url, 'https://keep-me.example.com');
    });
  });
}
