import 'package:flutter/foundation.dart';
import 'package:isar/isar.dart';
import 'package:path_provider/path_provider.dart';
import '../models/bookmark.dart';
import '../models/collection.dart';

class IsarRepository {
  static Future<Isar>? _openingDb;
  late Future<Isar> db;

  IsarRepository() {
    db = openDB();
  }

  Future<Isar> openDB() {
    final existing = Isar.getInstance();
    if (existing != null && existing.isOpen) {
      return Future.value(existing);
    }
    final inFlight = _openingDb;
    if (inFlight != null) {
      return inFlight;
    }
    final future = () async {
      final dir = await getApplicationDocumentsDirectory();
      final instance = Isar.getInstance();
      if (instance != null && instance.isOpen) {
        return instance;
      }
      return await Isar.open(
        [BookmarkSchema, BookmarkCollectionSchema],
        directory: dir.path,
        inspector: kDebugMode,
      );
    }();
    _openingDb = future;
    future.whenComplete(() {
      if (identical(_openingDb, future)) {
        _openingDb = null;
      }
    });
    return future;
  }

  // --- Collection Methods ---
  Future<List<BookmarkCollection>> getCollections({int? parentId}) async {
    final isar = await db;
    if (parentId != null) {
      return await isar.bookmarkCollections
          .filter()
          .parentIdEqualTo(parentId)
          .sortByCreatedAtDesc()
          .findAll();
    }
    return await isar.bookmarkCollections
        .filter()
        .parentIdIsNull()
        .sortByCreatedAtDesc()
        .findAll();
  }

  Future<List<BookmarkCollection>> getSubCollections(Id parentId) async {
    final isar = await db;
    return await isar.bookmarkCollections
        .filter()
        .parentIdEqualTo(parentId)
        .sortByCreatedAtDesc()
        .findAll();
  }

  Future<BookmarkCollection?> getCollection(Id id) async {
    final isar = await db;
    return await isar.bookmarkCollections.get(id);
  }

  Future<List<BookmarkCollection>> getAllCollections() async {
    final isar = await db;
    return await isar.bookmarkCollections.where().findAll();
  }

  Future<void> addCollection(BookmarkCollection collection) async {
    final isar = await db;
    await isar.writeTxn(() async {
      await isar.bookmarkCollections.put(collection);
    });
  }

  Future<void> deleteCollection(Id collectionId) async {
    final isar = await db;
    await isar.writeTxn(() async {
      final bookmarks = await isar.bookmarks
          .filter()
          .collection((q) => q.idEqualTo(collectionId))
          .findAll();
      for (final b in bookmarks) {
        b.collection.value = null;
        await b.collection.save();
      }
      final subCollections = await isar.bookmarkCollections
          .filter()
          .parentIdEqualTo(collectionId)
          .findAll();
      for (final sub in subCollections) {
        sub.parentId = null;
        await isar.bookmarkCollections.put(sub);
      }
      await isar.bookmarkCollections.delete(collectionId);
    });
  }

  // --- Bookmark Methods ---
  Future<Bookmark?> getBookmark(Id id) async {
    final isar = await db;
    final bookmark = await isar.bookmarks.get(id);
    if (bookmark != null && bookmark.collection.isAttached && !bookmark.collection.isLoaded) {
      await bookmark.collection.load();
    }
    return bookmark;
  }

  Future<void> _loadCollections(List<Bookmark> list) async {
    final toLoad = <Future<void>>[];
    for (final b in list) {
      if (b.collection.isAttached && !b.collection.isLoaded) {
        toLoad.add(b.collection.load());
      }
    }
    if (toLoad.isNotEmpty) {
      await Future.wait(toLoad);
    }
  }

  Future<List<Bookmark>> getBookmarks() async {
    final isar = await db;
    final list = await isar.bookmarks
        .where(sort: Sort.desc)
        .anyCreatedAt()
        .findAll();
    await _loadCollections(list);
    return list;
  }

  Future<List<Bookmark>> getBookmarksByCollection(Id collectionId) async {
    final isar = await db;
    final list = await isar.bookmarks
        .filter()
        .collection((q) => q.idEqualTo(collectionId))
        .sortByCreatedAtDesc()
        .findAll();
    await _loadCollections(list);
    return list;
  }

  Future<List<Bookmark>> getUnsortedBookmarks() async {
    final isar = await db;
    return await isar.bookmarks
        .filter()
        .collectionIsNull()
        .sortByCreatedAtDesc()
        .findAll();
  }

  Future<void> addBookmark(Bookmark bookmark) async {
    final isar = await db;
    await isar.writeTxn(() async {
      await isar.bookmarks.put(bookmark);
      await bookmark.collection.save();
    });
  }

  Future<void> updateBookmark(Bookmark bookmark) async {
    final isar = await db;
    if (bookmark.collection.isAttached && !bookmark.collection.isLoaded) {
      try {
        await bookmark.collection.load();
      } catch (_) {}
    }
    await isar.writeTxn(() async {
      await isar.bookmarks.put(bookmark);
      await bookmark.collection.save();
    });
  }

  Future<void> updateBookmarks(List<Bookmark> bookmarks) async {
    if (bookmarks.isEmpty) return;
    final isar = await db;
    await isar.writeTxn(() async {
      await isar.bookmarks.putAll(bookmarks);
      for (final bookmark in bookmarks) {
        await bookmark.collection.save();
      }
    });
  }
  
  Future<void> deleteBookmark(Id id) async {
    final isar = await db;
    await isar.writeTxn(() async {
      await isar.bookmarks.delete(id);
    });
  }

  Future<void> deleteBookmarks(List<Id> ids) async {
    if (ids.isEmpty) return;
    final isar = await db;
    await isar.writeTxn(() async {
      await isar.bookmarks.deleteAll(ids);
    });
  }
}
