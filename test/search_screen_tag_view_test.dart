import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';
import 'package:isar/isar.dart';
import 'package:save_later/models/bookmark.dart';
import 'package:save_later/models/collection.dart';
import 'package:save_later/repositories/isar_repository.dart';
import 'package:save_later/providers/providers.dart';
import 'package:save_later/ui/screens/search_screen.dart';
import 'package:save_later/ui/widgets/collection_grid_item.dart';
import 'package:save_later/ui/widgets/neo_tag_badge.dart';
import 'package:save_later/ui/widgets/pin_icon.dart';

class FakeIsarRepository implements IsarRepository {
  final List<BookmarkCollection> collections = [];
  final List<Bookmark> bookmarks = [];

  @override
  late Future<Isar> db = Future.error('No DB in test');

  @override
  Future<Isar> openDB() async => Future.error('No DB in test');

  @override
  Future<List<BookmarkCollection>> getCollections({int? parentId}) async => collections;

  @override
  Future<List<BookmarkCollection>> getSubCollections(Id parentId) async => [];

  @override
  Future<BookmarkCollection?> getCollection(Id id) async => null;

  @override
  Future<List<BookmarkCollection>> getAllCollections() async => collections;

  @override
  Future<void> addCollection(BookmarkCollection collection) async {
    collections.add(collection);
  }

  @override
  Future<void> deleteCollection(Id collectionId) async {
    collections.removeWhere((c) => c.id == collectionId);
  }

  @override
  Future<Bookmark?> getBookmark(Id id) async {
    try {
      return bookmarks.firstWhere((b) => b.id == id);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<Bookmark>> getBookmarks() async => bookmarks;

  @override
  Future<List<Bookmark>> getBookmarksByCollection(Id collectionId) async => [];

  @override
  Future<List<Bookmark>> getUnsortedBookmarks() async => bookmarks;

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

Widget buildTestApp({required Widget home}) {
  return MaterialApp(
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const [Locale('en', '')],
    home: home,
  );
}

void main() {
  group('SearchScreen Tags View', () {
    testWidgets('Tapping Tags stat switches to Tags view with highlighted card and tag badges', (tester) async {
      final fakeRepo = FakeIsarRepository();

      final bookmark1 = Bookmark()
        ..id = 1
        ..title = 'Pasta Carbonara'
        ..url = 'https://recipes.com/carbonara'
        ..tags = ['recipes', 'cooking'];

      final bookmark2 = Bookmark()
        ..id = 2
        ..title = 'Tokyo Trip Guide'
        ..url = 'https://travel.com/tokyo'
        ..tags = ['travel', 'japan'];

      final bookmark3 = Bookmark()
        ..id = 3
        ..title = 'Pizza Dough'
        ..url = 'https://recipes.com/pizza'
        ..tags = ['recipes'];

      fakeRepo.bookmarks.addAll([bookmark1, bookmark2, bookmark3]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: buildTestApp(
            home: const SearchScreen(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Initially in Overview mode: shows RECENTLY SAVED, hides Overview pill
      expect(find.text('RECENTLY SAVED'), findsOneWidget);
      expect(find.text('TAGS'), findsNothing);
      expect(find.text('Overview'), findsNothing);

      // Verify stats: 4 unique tags (recipes, cooking, travel, japan)
      expect(find.text('4'), findsOneWidget);
      expect(find.text('Tags'), findsOneWidget);

      // Tap on Tags stat tab
      await tester.tap(find.text('Tags'));
      await tester.pumpAndSettle();

      // Now TAGS section and Overview pill are displayed!
      expect(find.text('TAGS'), findsOneWidget);
      expect(find.text('RECENTLY SAVED'), findsNothing);
      expect(find.text('Overview'), findsOneWidget);

      // Verify the tag badges are present with counts
      expect(find.text('#recipes'), findsOneWidget);
      expect(find.text('2'), findsWidgets); // recipes has count 2
      expect(find.text('#travel'), findsOneWidget);
      expect(find.text('#cooking'), findsOneWidget);
      expect(find.text('#japan'), findsOneWidget);

      // Tap Overview button to return
      await tester.tap(find.text('Overview'));
      await tester.pumpAndSettle();

      // Back to Overview mode: Overview pill is hidden again
      expect(find.text('RECENTLY SAVED'), findsOneWidget);
      expect(find.text('TAGS'), findsNothing);
      expect(find.text('Overview'), findsNothing);
    });

    testWidgets('Tapping a tag badge filters to only bookmarks with that exact tag', (tester) async {
      final fakeRepo = FakeIsarRepository();

      final bookmark1 = Bookmark()
        ..id = 1
        ..title = 'Pasta Carbonara'
        ..url = 'https://recipes.com/carbonara'
        ..tags = ['recipes'];

      final bookmark2 = Bookmark()
        ..id = 2
        ..title = 'Tokyo Trip Guide'
        ..url = 'https://travel.com/tokyo'
        ..tags = ['travel'];

      // Bookmark with word 'recipes' in title, but tagged 'baking' (not 'recipes')
      final bookmark3 = Bookmark()
        ..id = 3
        ..title = 'Old Family Recipes'
        ..url = 'https://baking.com'
        ..tags = ['baking'];

      fakeRepo.bookmarks.addAll([bookmark1, bookmark2, bookmark3]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: buildTestApp(
            home: const SearchScreen(initialTab: LibraryTab.tags),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // In tags view
      expect(find.text('TAGS'), findsOneWidget);
      expect(find.text('#recipes'), findsOneWidget);

      // Tap on '#recipes' tag
      await tester.tap(find.text('#recipes'));
      await tester.pumpAndSettle();

      // Active tag section header is displayed without a Clear button
      expect(find.text('TAGGED #RECIPES'), findsOneWidget);
      expect(find.text('Clear'), findsNothing);
      // Results should show Pasta Carbonara (tagged recipes)
      expect(find.text('Pasta Carbonara'), findsOneWidget);
      // Tokyo Trip Guide (tagged travel) should not show
      expect(find.text('Tokyo Trip Guide'), findsNothing);
      // Bookmark with word 'recipes' in title but tagged 'baking' must NOT appear
      expect(find.text('Old Family Recipes'), findsNothing);

      // Tapping the selected tag again clears the tag filter
      await tester.tap(find.text('#recipes'));
      await tester.pumpAndSettle();

      expect(find.text('TAGGED #RECIPES'), findsNothing);
      expect(find.text('Tap any tag above to view its bookmarks'), findsOneWidget);
    });

    testWidgets('Tapping Collections stat switches to Collections view', (tester) async {
      final fakeRepo = FakeIsarRepository();
      final col1 = BookmarkCollection()
        ..id = 1
        ..name = 'Design Resources'
        ..colorHex = 'FF5733'
        ..iconCodePoint = Icons.folder_outlined.codePoint
        ..iconFontFamily = 'MaterialIcons';
      fakeRepo.collections.add(col1);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: buildTestApp(
            home: const SearchScreen(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Tap on Collections stat tab
      await tester.tap(find.text('Collections'));
      await tester.pumpAndSettle();

      // Collections header and list item should be visible
      expect(find.text('COLLECTIONS'), findsOneWidget);
      expect(find.byType(SliverList), findsOneWidget);
      expect(find.byType(CollectionGridItem), findsNothing);
      expect(find.text('Design Resources'), findsOneWidget);
      expect(find.text('0 items'), findsOneWidget);
    });

    testWidgets('Tapping Saves stat switches to Saves view with all saves', (tester) async {
      final fakeRepo = FakeIsarRepository();
      final b1 = Bookmark()
        ..id = 1
        ..title = 'Unique Save Title'
        ..url = 'https://example.com/save';
      fakeRepo.bookmarks.add(b1);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: buildTestApp(
            home: const SearchScreen(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Tap on Saves stat tab
      await tester.tap(find.text('Saves'));
      await tester.pumpAndSettle();

      // Saves header and bookmark should be visible
      expect(find.text('SAVES'), findsOneWidget);
      expect(find.text('Unique Save Title'), findsOneWidget);
    });

    testWidgets('Tapping Pinned stat switches to Pinned view or empty state', (tester) async {
      final fakeRepo = FakeIsarRepository();
      final b1 = Bookmark()
        ..id = 1
        ..title = 'Pinned Bookmark'
        ..url = 'https://example.com/pinned'
        ..isPinned = true;
      fakeRepo.bookmarks.add(b1);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: buildTestApp(
            home: const SearchScreen(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Tap on Pinned stat tab
      await tester.tap(find.text('Pinned'));
      await tester.pumpAndSettle();

      // Pinned header and bookmark should be visible
      expect(find.text('PINNED'), findsOneWidget);
      expect(find.text('Pinned Bookmark'), findsOneWidget);

      // Verify custom PinIcon is used, not Flutter default Icons.push_pin_outlined
      expect(find.byType(PinIcon), findsWidgets);
      expect(find.byIcon(Icons.push_pin_outlined), findsNothing);
    });

    testWidgets('When library has no tags, empty state is displayed without dummy tags', (tester) async {
      final fakeRepo = FakeIsarRepository();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: buildTestApp(
            home: const SearchScreen(initialTab: LibraryTab.tags),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // TAGS header is present with count 0
      expect(find.text('TAGS'), findsOneWidget);
      expect(find.text('0'), findsWidgets);

      // Empty state is rendered
      expect(find.text('No tags yet'), findsOneWidget);
      expect(find.text('Add tags to your bookmarks to browse them here'), findsOneWidget);

      // Dummy sample tags are NOT rendered
      expect(find.text('#recipes'), findsNothing);
      expect(find.text('#travel'), findsNothing);
      expect(find.text('#design'), findsNothing);
      expect(find.text('#japan'), findsNothing);
    });

    testWidgets('SAVES section header scrolls away when swiping down', (tester) async {
      final fakeRepo = FakeIsarRepository();
      for (int i = 0; i < 12; i++) {
        fakeRepo.bookmarks.add(
          Bookmark()
            ..id = i + 1
            ..title = 'Save Item $i'
            ..url = 'https://example.com/$i'
            ..createdAt = DateTime.now().subtract(Duration(minutes: i)),
        );
      }

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: buildTestApp(
            home: const SearchScreen(initialTab: LibraryTab.saves),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SAVES'), findsOneWidget);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
      await tester.pumpAndSettle();

      final scrollTop = tester.getTopLeft(find.byType(CustomScrollView)).dy;
      final savesBottom = tester.getBottomLeft(find.text('SAVES')).dy;
      expect(savesBottom, lessThanOrEqualTo(scrollTop));
    });
  });

  group('NeoTagBadge widget', () {
    testWidgets('Renders tag with custom color, text color, and count', (tester) async {
      bool tapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: NeoTagBadge(
                name: 'customtag',
                count: 42,
                color: const Color(0xFFFF7E33),
                tilt: -0.035,
                onTap: () {
                  tapped = true;
                },
              ),
            ),
          ),
        ),
      );

      expect(find.text('#customtag'), findsOneWidget);
      expect(find.text('42'), findsOneWidget);

      await tester.tap(find.text('#customtag'));
      await tester.pumpAndSettle();

      expect(tapped, isTrue);
    });
  });
}
