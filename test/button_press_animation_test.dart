import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:save_later/ui/widgets/neo_button.dart';
import 'package:save_later/ui/widgets/neo_pressable.dart';

void main() {
  group('NeoButton touch responsiveness (Emil Kowalski principles)', () {
    testWidgets('animates immediately on touch down and completes on release', (tester) async {
      bool pressed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: NeoButton(
                onPressed: () => pressed = true,
                child: const Text('Touch Me'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final buttonFinder = find.text('Touch Me');
      expect(buttonFinder, findsOneWidget);

      // Touch down
      final gesture = await tester.startGesture(tester.getCenter(buttonFinder));
      await tester.pump(const Duration(milliseconds: 30));

      // Should be animating down (not yet triggered)
      expect(pressed, isFalse);

      // Release
      await gesture.up();
      await tester.pumpAndSettle();

      // Triggered after completion
      expect(pressed, isTrue);
    });

    testWidgets('cancels press animation when dragged beyond scroll threshold', (tester) async {
      bool pressed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: NeoButton(
                onPressed: () => pressed = true,
                child: const Text('Scroll Me'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final buttonFinder = find.text('Scroll Me');
      final gesture = await tester.startGesture(tester.getCenter(buttonFinder));
      await tester.pump(const Duration(milliseconds: 20));

      // Drag vertically beyond threshold (scrolling)
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump(const Duration(milliseconds: 20));

      await gesture.up();
      await tester.pumpAndSettle();

      expect(pressed, isFalse);
    });

    testWidgets('tester.tap invokes onPressed', (tester) async {
      bool pressed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: NeoButton(
                onPressed: () => pressed = true,
                child: const Text('Tap Me'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Tap Me'));
      await tester.pumpAndSettle();

      expect(pressed, isTrue);
    });
  });

  group('NeoPressable touch responsiveness (Emil Kowalski principles)', () {
    testWidgets('animates immediately on touch down and completes on release', (tester) async {
      bool tapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: NeoPressable(
                onTap: () => tapped = true,
                builder: (context, t, shadow) {
                  return Container(
                    width: 100,
                    height: 50,
                    color: Colors.amber,
                    child: const Text('Pressable'),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final finder = find.text('Pressable');
      final gesture = await tester.startGesture(tester.getCenter(finder));
      await tester.pump(const Duration(milliseconds: 30));

      expect(tapped, isFalse);

      await gesture.up();
      await tester.pumpAndSettle();

      expect(tapped, isTrue);
    });

    testWidgets('cancels press animation when dragged beyond threshold', (tester) async {
      bool tapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: NeoPressable(
                onTap: () => tapped = true,
                builder: (context, t, shadow) {
                  return Container(
                    width: 100,
                    height: 50,
                    color: Colors.amber,
                    child: const Text('Drag Pressable'),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final finder = find.text('Drag Pressable');
      final gesture = await tester.startGesture(tester.getCenter(finder));
      await tester.pump(const Duration(milliseconds: 20));

      await gesture.moveBy(const Offset(0, 30));
      await tester.pump(const Duration(milliseconds: 20));

      await gesture.up();
      await tester.pumpAndSettle();

      expect(tapped, isFalse);
    });

    testWidgets('reliably triggers onTap even with finger micro-movement during touch', (tester) async {
      bool tapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: NeoPressable(
                onTap: () => tapped = true,
                builder: (context, t, shadow) {
                  return Container(
                    width: 150,
                    height: 100,
                    color: Colors.blue,
                    child: const Text('Micro-move Pressable'),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final finder = find.text('Micro-move Pressable');
      final gesture = await tester.startGesture(tester.getCenter(finder));
      await tester.pump(const Duration(milliseconds: 20));

      // Simulate human thumb centroid shifting 15px (which used to be cancelled by 14px threshold)
      await gesture.moveBy(const Offset(5, 14));
      await tester.pump(const Duration(milliseconds: 20));

      await gesture.up();
      await tester.pumpAndSettle();

      expect(tapped, isTrue);
    });

    testWidgets(
      'animates immediately on soft/quick tap inside a CustomScrollView',
      (tester) async {
        bool tapped = false;
        double latestT = 0.0;
        double maxObservedT = 0.0;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  SliverList(
                    delegate: SliverChildListDelegate([
                      NeoPressable(
                        onTap: () => tapped = true,
                        builder: (context, t, shadow) {
                          latestT = t;
                          if (t > maxObservedT) maxObservedT = t;
                          return Container(
                            width: 200,
                            height: 60,
                            color: Colors.amber,
                            child: const Text('Scrollable Collection'),
                          );
                        },
                      ),
                    ]),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final finder = find.text('Scrollable Collection');
        final gesture = await tester.startGesture(tester.getCenter(finder));

        // Pump start frame for Ticker, then 20ms (< 100ms kPressTimeout):
        // press-down must already be animating
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        expect(latestT, greaterThan(0.0));
        expect(tapped, isFalse);

        // Release quickly (soft tap) before 60ms press-down finishes
        await gesture.up();
        expect(tapped, isTrue);

        // Settle frame-by-frame: press-down reaches full depth (1.0) before springing back to 0.0
        await tester.pumpAndSettle(const Duration(milliseconds: 16));
        expect(maxObservedT, equals(1.0));
        expect(latestT, equals(0.0));
      },
    );

    testWidgets(
      'cancels press feedback when scrolling inside a CustomScrollView',
      (tester) async {
        bool tapped = false;
        double latestT = 0.0;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  SliverList(
                    delegate: SliverChildListDelegate([
                      NeoPressable(
                        onTap: () => tapped = true,
                        builder: (context, t, shadow) {
                          latestT = t;
                          return Container(
                            width: 200,
                            height: 60,
                            color: Colors.amber,
                            child: const Text('Scrollable Drag'),
                          );
                        },
                      ),
                      const SizedBox(height: 1000),
                    ]),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final finder = find.text('Scrollable Drag');
        final gesture = await tester.startGesture(tester.getCenter(finder));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        expect(latestT, greaterThan(0.0));

        // Drag vertically beyond 20px scroll threshold
        await gesture.moveBy(const Offset(0, -30));
        await gesture.up();
        await tester.pumpAndSettle();

        expect(tapped, isFalse);
        expect(latestT, equals(0.0));
      },
    );
  });
}
