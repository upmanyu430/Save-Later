import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:save_later/main.dart';
import 'package:save_later/models/bookmark.dart';
import 'package:save_later/models/collection.dart';
import 'package:save_later/providers/app_settings_provider.dart';
import 'package:save_later/providers/providers.dart';
import 'package:save_later/repositories/isar_repository.dart';

class _FakeIsarRepository implements IsarRepository {
  final List<Bookmark> bookmarks = [];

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
  Future<Bookmark?> getBookmark(Id id) async => null;

  @override
  Future<List<Bookmark>> getBookmarks() async => List.of(bookmarks);

  @override
  Future<List<Bookmark>> getBookmarksByCollection(Id collectionId) async => [];

  @override
  Future<List<Bookmark>> getUnsortedBookmarks() async => List.of(bookmarks);

  @override
  Future<void> addBookmark(Bookmark bookmark) async {
    bookmarks.add(bookmark);
  }

  @override
  Future<void> updateBookmark(Bookmark bookmark) async {}

  @override
  Future<void> updateBookmarks(List<Bookmark> updated) async {}

  @override
  Future<void> deleteBookmark(Id id) async {}

  @override
  Future<void> deleteBookmarks(List<Id> ids) async {}
}

void main() {
  testWidgets(
    'SaveLaterApp refreshes library providers when resumed after background share save',
    (tester) async {
      final fakeRepo = _FakeIsarRepository();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(fakeRepo),
            appSettingsProvider.overrideWith(
              (ref) => AppSettingsNotifier(
                initialDarkMode: false,
                initialHapticFeedback: false,
              ),
            ),
          ],
          child: const SaveLaterApp(
            hasSeenWelcome: true,
            hapticFeedback: false,
            skipLaunchAnimation: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('0 items'), findsOneWidget);

      // Simulate another activity/engine saving a bookmark to Isar while app is backgrounded.
      fakeRepo.bookmarks.add(
        Bookmark()
          ..id = 1
          ..url = 'https://example.com'
          ..title = 'Example'
          ..sourceDomain = 'example.com'
          ..createdAt = DateTime.now()
          ..isRead = false,
      );

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.text('1 item'), findsOneWidget);
    },
  );
}
