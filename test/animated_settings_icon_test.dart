import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:save_later/ui/widgets/animated_settings_icon.dart';

void main() {
  testWidgets('AnimatedSettingsIcon plays pop scale animation when triggerCount increments', (tester) async {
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

    Transform getScaleTransform() => tester.widget<Transform>(
          find
              .descendant(
                of: find.byType(AnimatedSettingsIcon),
                matching: find.byType(Transform),
              )
              .at(1),
        );

    expect(getScaleTransform().transform.storage[0], closeTo(1.0, 0.001));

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

    // Mid-animation: scale should deviate from 1.0 (dip or overshoot).
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(getScaleTransform().transform.storage[0], isNot(closeTo(1.0, 0.01)));

    // After settling: back to exact rest scale with no lingering frames.
    await tester.pumpAndSettle();
    expect(getScaleTransform().transform.storage[0], closeTo(1.0, 0.001));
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
