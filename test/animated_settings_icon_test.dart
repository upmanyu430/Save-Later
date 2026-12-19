import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:save_later/ui/widgets/animated_settings_icon.dart';

void main() {
  double readIconScale(WidgetTester tester) {
    // Transform order inside AnimatedSettingsIcon: tileScale -> iconRotation -> iconScale.
    final transforms = find.descendant(
      of: find.byType(AnimatedSettingsIcon),
      matching: find.byType(Transform),
    );
    return tester.widget<Transform>(transforms.at(2)).transform.storage[0];
  }

  testWidgets('AnimatedSettingsIcon plays smooth damped-spring animation on trigger', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AnimatedSettingsIcon(
            icon: Icons.bolt,
            triggerCount: 0,
          ),
        ),
      ),
    );

    expect(readIconScale(tester), closeTo(1.0, 0.001));

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AnimatedSettingsIcon(
            icon: Icons.bolt,
            triggerCount: 1,
          ),
        ),
      ),
    );

    // Compression phase (~75 ms into 420 ms animation).
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 75));
    final compressed = readIconScale(tester);
    expect(compressed, lessThan(0.95));
    expect(compressed, greaterThan(0.84));

    // Overshoot phase (~260 ms into 420 ms animation).
    await tester.pump(const Duration(milliseconds: 185));
    final overshoot = readIconScale(tester);
    expect(overshoot, greaterThan(1.01));
    expect(overshoot, lessThan(1.10));

    // Clean settle with no lingering frames.
    await tester.pumpAndSettle();
    expect(readIconScale(tester), closeTo(1.0, 0.001));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('AnimatedSettingsIcon handles rapid re-triggers cleanly', (tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AnimatedSettingsIcon(
              icon: Icons.language,
              triggerCount: i,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 60));
    }

    await tester.pumpAndSettle();
    expect(readIconScale(tester), closeTo(1.0, 0.001));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('AnimatedSettingsIcon skips animation when Reduce Motion is enabled', (tester) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          home: Scaffold(
            body: AnimatedSettingsIcon(
              icon: Icons.notifications_none,
              triggerCount: 0,
            ),
          ),
        ),
      ),
    );

    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          home: Scaffold(
            body: AnimatedSettingsIcon(
              icon: Icons.notifications_none,
              triggerCount: 1,
            ),
          ),
        ),
      ),
    );

    final settledFrames = await tester.pumpAndSettle();
    expect(settledFrames, 1);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
