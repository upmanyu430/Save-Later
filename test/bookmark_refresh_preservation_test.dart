import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:metadata_fetch/metadata_fetch.dart';
import 'package:save_later/models/bookmark.dart';
import 'package:save_later/models/collection.dart';
import 'package:save_later/providers/providers.dart';
import 'package:save_later/repositories/isar_repository.dart';
import 'package:save_later/utils/url_helper.dart';

class _FakeRepo implements IsarRepository {
  @override
  late Future<Isar> db = Future.error('No DB in test');

  Bookmark? lastUpdatedBookmark;
  int updateCallCount = 0;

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
  Future<List<Bookmark>> getBookmarks() async => [];

  @override
  Future<List<Bookmark>> getBookmarksByCollection(Id collectionId) async => [];

  @override
  Future<List<Bookmark>> getUnsortedBookmarks() async => [];

  @override
  Future<void> addBookmark(Bookmark bookmark) async {}

  @override
  Future<void> updateBookmark(Bookmark bookmark) async {
    updateCallCount++;
    lastUpdatedBookmark = bookmark;
  }

  @override
  Future<void> updateBookmarks(List<Bookmark> updated) async {
    updateCallCount += updated.length;
    if (updated.isNotEmpty) {
      lastUpdatedBookmark = updated.last;
    }
  }

  @override
  Future<void> deleteBookmark(Id id) async {}

  @override
  Future<void> deleteBookmarks(List<Id> ids) async {}
}

class _FakeMetadataFetcher implements MetadataFetcher {
  final Metadata? metadata;

  _FakeMetadataFetcher(this.metadata);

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
  }) async =>
      metadata;
}

void main() {
  group('refreshMetadata preserves user edits', () {
    test('keeps custom title, custom image, and notes while updating description', () async {
      final repo = _FakeRepo();
      final meta = Metadata()
        ..title = 'Fetched Default Title'
        ..description = 'Fresh description'
        ..image = 'https://example.com/default-logo.png';

      final bookmark = Bookmark()
        ..id = 1
        ..url = 'https://example.com/post'
        ..title = 'My Custom Headline'
        ..isTitleCustom = true
        ..imageUrl = '/data/user/0/app/bookmark_images/custom.png'
        ..isImageCustom = true
        ..description = 'Old description'
        ..notes = 'Keep my notes safe';

      final container = ProviderContainer(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          metadataFetcherProvider.overrideWithValue(_FakeMetadataFetcher(meta)),
        ],
      );
      addTearDown(container.dispose);

      await container.read(bookmarkNotifierProvider.notifier).refreshMetadata(bookmark);

      expect(bookmark.title, 'My Custom Headline');
      expect(bookmark.imageUrl, '/data/user/0/app/bookmark_images/custom.png');
      expect(bookmark.notes, 'Keep my notes safe');
      expect(bookmark.description, 'Fresh description');
      expect(repo.updateCallCount, 1);
    });

    test('protects existing local image paths even when isImageCustom is false', () async {
      final repo = _FakeRepo();
      final meta = Metadata()
        ..title = 'New Title'
        ..description = 'New Desc'
        ..image = 'https://example.com/new-logo.png';

      final bookmark = Bookmark()
        ..id = 2
        ..url = 'https://example.com/legacy-custom-img'
        ..title = 'Old Title'
        ..isTitleCustom = false
        ..imageUrl = '/data/user/0/app/bookmark_images/legacy.jpg'
        ..isImageCustom = false;

      final container = ProviderContainer(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          metadataFetcherProvider.overrideWithValue(_FakeMetadataFetcher(meta)),
        ],
      );
      addTearDown(container.dispose);

      await container.read(bookmarkNotifierProvider.notifier).refreshMetadata(bookmark);

      expect(bookmark.title, 'New Title');
      expect(bookmark.description, 'New Desc');
      expect(bookmark.imageUrl, '/data/user/0/app/bookmark_images/legacy.jpg');
    });

    test('updates title, image, and description when none are custom', () async {
      final repo = _FakeRepo();
      final meta = Metadata()
        ..title = 'Updated Title'
        ..description = 'Updated Description'
        ..image = 'https://example.com/updated.png';

      final bookmark = Bookmark()
        ..id = 3
        ..url = 'https://example.com/article'
        ..title = 'Old Title'
        ..description = 'Old Description'
        ..imageUrl = 'https://example.com/old.png'
        ..isTitleCustom = false
        ..isImageCustom = false
        ..notes = 'Still here';

      final container = ProviderContainer(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          metadataFetcherProvider.overrideWithValue(_FakeMetadataFetcher(meta)),
        ],
      );
      addTearDown(container.dispose);

      await container.read(bookmarkNotifierProvider.notifier).refreshMetadata(bookmark);

      expect(bookmark.title, 'Updated Title');
      expect(bookmark.description, 'Updated Description');
      expect(bookmark.imageUrl, 'https://example.com/updated.png');
      expect(bookmark.notes, 'Still here');
    });

    test('updateTitle and updateImageUrl set custom flags and persist', () async {
      final repo = _FakeRepo();
      final bookmark = Bookmark()
        ..id = 4
        ..url = 'https://example.com'
        ..title = 'Default'
        ..imageUrl = 'https://example.com/default.png';

      final container = ProviderContainer(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(bookmarkNotifierProvider.notifier);
      await notifier.updateTitle(bookmark, '  My Headline  ');
      expect(bookmark.title, 'My Headline');
      expect(bookmark.isTitleCustom, isTrue);

      await notifier.updateImageUrl(bookmark, '/tmp/new.png');
      expect(bookmark.imageUrl, '/tmp/new.png');
      expect(bookmark.isImageCustom, isTrue);
      expect(repo.updateCallCount, 2);
    });
  });
}
