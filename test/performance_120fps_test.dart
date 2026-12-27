import 'package:flutter/material.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:save_later/models/bookmark.dart';
import 'package:save_later/models/collection.dart';
import 'package:save_later/providers/providers.dart';
import 'package:save_later/theme/app_theme.dart';
import 'package:save_later/ui/screens/bookmark_detail_screen.dart';
import 'package:save_later/ui/screens/search_screen.dart';
import 'package:save_later/ui/widgets/bookmark_grid_item.dart';
import 'package:save_later/ui/widgets/empty_collection_view.dart';
import 'package:save_later/ui/widgets/folder_box.dart';
import 'package:save_later/ui/widgets/neo_button.dart';
import 'package:save_later/ui/widgets/neo_pressable.dart';
import 'package:save_later/ui/widgets/neo_tag_badge.dart';

class _BuildCountProbe extends StatelessWidget {
  final VoidCallback onBuild;
  final String label;

  const _BuildCountProbe({
    required this.onBuild,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    onBuild();
    return Text(label);
  }
}

Widget _wrapWithLocalizations(Widget home) {
  return MaterialApp(
    theme: AppTheme.lightTheme,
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
  testWidgets(
    'NeoButton animates across 120fps (8.33ms) frame steps without rebuilding child',
    (tester) async {
      var childBuilds = 0;
      var pressed = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Center(
              child: NeoButton(
                enableFeedback: false,
                onPressed: () => pressed = true,
                child: _BuildCountProbe(
                  label: 'Press 120fps',
                  onBuild: () => childBuilds++,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(childBuilds, 1);

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Press 120fps')),
      );
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
      await gesture.up();
      for (var i = 0; i < 16; i++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
      await tester.pumpAndSettle();

      expect(pressed, isTrue);
      expect(childBuilds, 1);
    },
  );

  testWidgets(
    'NeoPressable childBuilder animates across 120fps frame steps without rebuilding static child',
    (tester) async {
      var childBuilds = 0;
      var tapped = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Center(
              child: NeoPressable(
                enableFeedback: false,
                onTap: () => tapped = true,
                child: _BuildCountProbe(
                  label: 'Card Content',
                  onBuild: () => childBuilds++,
                ),
                childBuilder: (context, t, shadow, child) {
                  return Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border.all(width: 2),
                      boxShadow: [
                        BoxShadow(offset: Offset(shadow, shadow)),
                      ],
                    ),
                    child: child,
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(childBuilds, 1);

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Card Content')),
      );
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
      await gesture.up();
      await tester.pumpAndSettle();

      expect(tapped, isTrue);
      expect(childBuilds, 1);
    },
  );

  testWidgets('FolderBox animates cleanly at 120fps steps', (tester) async {
    var tapped = false;

    await tester.pumpWidget(
      _wrapWithLocalizations(
        Scaffold(
          body: Center(
            child: SizedBox(
              width: 180,
              height: 160,
              child: FolderBox(
                title: 'Design',
                itemCountText: '12 items',
                folderColor: AppTheme.accent,
                onTap: () => tapped = true,
                hasNewItems: true,
                newCount: 3,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final gesture =
        await tester.startGesture(tester.getCenter(find.text('Design')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(microseconds: 8333));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(tapped, isTrue);
  });

  testWidgets(
    'SearchScreen virtualizes 100 bookmarks in Saves tab and filters without rebuilding outer shell',
    (tester) async {
      tester.view.physicalSize = const Size(600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final bookmarks = List<Bookmark>.generate(
        100,
        (i) => Bookmark()
          ..id = i + 1
          ..url = 'https://example.com/$i'
          ..title = i == 99 ? 'Unique Needle Item' : 'Saved Item $i'
          ..sourceDomain = 'example.com'
          ..createdAt = DateTime(2026, 1, 1).add(Duration(minutes: i))
          ..isRead = i.isEven,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            allCollectionsProvider.overrideWith((ref) async => []),
            bookmarksProvider.overrideWith((ref) async => bookmarks),
          ],
          child: _wrapWithLocalizations(
            const SearchScreen(initialTab: LibraryTab.saves),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // SliverGrid must virtualize off-screen rows instead of building all 100.
      final builtCount = find.byType(BookmarkGridItem).evaluate().length;
      expect(builtCount, greaterThan(0));
      expect(builtCount, lessThan(40));

      // Typing filters cleanly to matching item.
      await tester.enterText(find.byType(TextField), 'Needle');
      await tester.pump();
      expect(find.text('Unique Needle Item'), findsOneWidget);
      expect(find.byType(BookmarkGridItem), findsOneWidget);
    },
  );

  testWidgets(
    'BookmarkDetailScreen toggles floating top bar via ValueNotifier cleanly on scroll',
    (tester) async {
      tester.view.physicalSize = const Size(412, 560);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final bookmark = Bookmark()
        ..id = 1
        ..url = 'https://example.com'
        ..title = 'Scroll Smoothness Test With A Long Multi Line Title'
        ..description = 'Long description text ' * 30
        ..notes = 'Long notes ' * 30
        ..tags = ['perf', 'flutter', 'smooth', '120fps', 'rendering', 'ui'];

      await tester.pumpWidget(
        ProviderScope(
          child: _wrapWithLocalizations(
            BookmarkDetailScreen(bookmark: bookmark),
          ),
        ),
      );
      await tester.pumpAndSettle();

      var slide = tester.widget<AnimatedSlide>(find.byType(AnimatedSlide));
      expect(slide.offset, Offset.zero);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
      await tester.pumpAndSettle();

      slide = tester.widget<AnimatedSlide>(find.byType(AnimatedSlide));
      expect(slide.offset, const Offset(0, -1.3));
    },
  );

  test(
    'collectionStatsProvider computes unsorted and per-collection counts in a single pass',
    () async {
      final col1 = BookmarkCollection()
        ..id = 10
        ..name = 'Work'
        ..colorHex = 'FFFFD166'
        ..iconCodePoint = 0xe2c7
        ..iconFontFamily = kStoredIconFontFamily;
      final col2 = BookmarkCollection()
        ..id = 20
        ..name = 'Read'
        ..colorHex = 'FF3AC19F'
        ..iconCodePoint = 0xe2c7
        ..iconFontFamily = kStoredIconFontFamily;

      final b1 = Bookmark()
        ..id = 1
        ..url = 'https://a.com'
        ..isRead = false;
      final b2 = Bookmark()
        ..id = 2
        ..url = 'https://b.com'
        ..isRead = true;
      b2.collection.value = col1;
      final b3 = Bookmark()
        ..id = 3
        ..url = 'https://c.com'
        ..isRead = false;
      b3.collection.value = col1;
      final b4 = Bookmark()
        ..id = 4
        ..url = 'https://d.com'
        ..isRead = false;
      b4.collection.value = col2;

      final container = ProviderContainer(
        overrides: [
          bookmarksProvider.overrideWith((ref) async => [b1, b2, b3, b4]),
        ],
      );
      addTearDown(container.dispose);

      await container.read(bookmarksProvider.future);
      final stats = container.read(collectionStatsProvider).requireValue;

      expect(stats.unsortedTotal, 1);
      expect(stats.unsortedUnread, 1);
      expect(stats.byCollection[10]?.total, 2);
      expect(stats.byCollection[10]?.unread, 1);
      expect(stats.byCollection[20]?.total, 1);
      expect(stats.byCollection[20]?.unread, 1);
    },
  );

  testWidgets(
    'ActionStripButton uses Transform.scale instead of Positioned size animation and isolates with RepaintBoundary',
    (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Row(
              children: [
                ActionStripButton(
                  icon: Icons.share_outlined,
                  label: 'Share',
                  color: const Color(0xFF7B61FF),
                  onTap: () => tapped = true,
                ),
              ],
            ),
          ),
        ),
      );

      expect(
        find.ancestor(
          of: find.text('Share'),
          matching: find.byType(RepaintBoundary),
        ),
        findsWidgets,
      );

      final gesture =
          await tester.startGesture(tester.getCenter(find.text('Share')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));

      // While pressed, recess bars remain fixed 3dp / 2dp inside Positioned
      // and animate via Transform.scale rather than changing Positioned size.
      final positioned = tester
          .widgetList<Positioned>(
            find.descendant(
              of: find.byType(ActionStripButton),
              matching: find.byType(Positioned),
            ),
          )
          .toList();
      expect(positioned.length, 2);
      expect(positioned[0].height, 3.0);
      expect(positioned[1].width, 2.0);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(tapped, isTrue);
    },
  );

  testWidgets(
    'FolderBox keeps LayoutBuilder outside NeoPressable animation ticks',
    (tester) async {
      await tester.pumpWidget(
        _wrapWithLocalizations(
          Scaffold(
            body: Center(
              child: SizedBox(
                width: 180,
                height: 160,
                child: FolderBox(
                  title: 'Perf',
                  itemCountText: '3 items',
                  folderColor: AppTheme.accent,
                  onTap: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // LayoutBuilder must wrap NeoPressable, not sit inside NeoPressable.
      expect(
        find.descendant(
          of: find.byType(NeoPressable),
          matching: find.byType(LayoutBuilder),
        ),
        findsNothing,
      );
    },
  );

  testWidgets(
    'NeoTagBadge isolates press translation with RepaintBoundary and keeps label subtree constant',
    (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Center(
              child: NeoTagBadge(
                name: 'perf',
                count: 9,
                onTap: () => tapped = true,
              ),
            ),
          ),
        ),
      );

      final textBefore = tester.widget<Text>(find.text('#perf'));
      final gesture =
          await tester.startGesture(tester.getCenter(find.text('#perf')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
      expect(identical(tester.widget<Text>(find.text('#perf')), textBefore), isTrue);
      expect(
        find.ancestor(
          of: find.text('#perf'),
          matching: find.byType(RepaintBoundary),
        ),
        findsWidgets,
      );

      await gesture.up();
      await tester.pumpAndSettle();
      expect(tapped, isTrue);
    },
  );

  testWidgets(
    'EmptyFolderGraphic animates without Opacity saveLayer widget',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: EmptyFolderGraphic(animate: true),
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.descendant(
          of: find.byType(EmptyFolderGraphic),
          matching: find.byType(Opacity),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(EmptyFolderGraphic),
          matching: find.byType(RepaintBoundary),
        ),
        findsOneWidget,
      );

      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'NeoButton does not rebuild Container/BoxDecoration across 120fps press frames',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Center(
              child: NeoButton(
                enableFeedback: false,
                onPressed: () {},
                child: const Text('Static Surface'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final containerFinder = find.descendant(
        of: find.byType(NeoButton),
        matching: find.byType(Container),
      );
      final containerBefore = tester.widget<Container>(containerFinder.first);

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Static Surface')),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(microseconds: 8333));
        expect(
          identical(tester.widget<Container>(containerFinder.first), containerBefore),
          isTrue,
        );
      }

      await gesture.up();
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'FolderBox does not rebuild body Container/BoxDecoration across 120fps press frames',
    (tester) async {
      await tester.pumpWidget(
        _wrapWithLocalizations(
          Scaffold(
            body: Center(
              child: SizedBox(
                width: 180,
                height: 160,
                child: FolderBox(
                  title: 'Static Folder',
                  itemCountText: '5 items',
                  folderColor: AppTheme.accent,
                  onTap: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final bodyFinder = find.ancestor(
        of: find.text('Static Folder'),
        matching: find.byType(Container),
      );
      final bodyBefore = tester.widget<Container>(bodyFinder.first);

      final gesture =
          await tester.startGesture(tester.getCenter(find.text('Static Folder')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(microseconds: 8333));
        expect(
          identical(tester.widget<Container>(bodyFinder.first), bodyBefore),
          isTrue,
        );
      }

      await gesture.up();
      await tester.pumpAndSettle();
    },
  );
}
