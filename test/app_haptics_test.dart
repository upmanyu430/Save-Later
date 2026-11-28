import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:save_later/providers/app_settings_provider.dart';
import 'package:save_later/theme/app_theme.dart';
import 'package:save_later/ui/screens/settings_screen.dart';
import 'package:save_later/ui/widgets/neo_button.dart';
import 'package:save_later/ui/widgets/neo_pressable.dart';
import 'package:save_later/ui/widgets/neo_switch.dart';
import 'package:save_later/ui/widgets/theme_transition_overlay.dart';
import 'package:save_later/utils/app_haptics.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _buildTestApp({
  required Widget home,
  required AppSettingsState settings,
}) {
  return MaterialApp(
    theme: AppTheme.lightTheme,
    darkTheme: AppTheme.darkTheme,
    themeMode: settings.themeMode,
    locale: settings.locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: home,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final hapticCalls = <String>[];

  setUp(() {
    hapticCalls.clear();
    AppHaptics.resetForTesting(enabled: true);

    dotenv.loadFromString(
      envString:
          'APP_NAME=Save Later\nSUPPORT_EMAIL=support@example.com\nPLAY_STORE_URL=https://play.google.com/store/apps/details?id=app.savelater.app\n',
    );
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Save Later',
      packageName: 'app.savelater.app',
      version: '1.7.2',
      buildNumber: '21',
      buildSignature: '',
    );

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        hapticCalls.add(call.arguments?.toString() ?? 'vibrate');
      }
      return null;
    });
  });

  tearDown(() {
    AppHaptics.resetForTesting(enabled: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  group('AppHaptics unit tests', () {
    test('calls platform channel when enabled', () async {
      AppHaptics.setEnabled(true);

      await AppHaptics.lightImpact();
      expect(hapticCalls, ['HapticFeedbackType.lightImpact']);

      await AppHaptics.mediumImpact();
      expect(hapticCalls.last, 'HapticFeedbackType.mediumImpact');

      await AppHaptics.heavyImpact();
      expect(hapticCalls.last, 'HapticFeedbackType.heavyImpact');

      await AppHaptics.selectionClick();
      expect(hapticCalls.last, 'HapticFeedbackType.selectionClick');

      await AppHaptics.vibrate();
      expect(hapticCalls.last, 'vibrate');
      expect(hapticCalls.length, 5);
    });

    test('suppresses all platform calls when disabled', () async {
      AppHaptics.setEnabled(false);

      await AppHaptics.lightImpact();
      await AppHaptics.mediumImpact();
      await AppHaptics.heavyImpact();
      await AppHaptics.selectionClick();
      await AppHaptics.vibrate();

      expect(hapticCalls, isEmpty);
    });
  });

  group('NeoButton and NeoPressable haptic suppression', () {
    testWidgets('NeoButton triggers haptic when enabled, suppresses when disabled', (tester) async {
      var pressed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: NeoButton(
                onPressed: () => pressed = true,
                child: const Text('Button'),
              ),
            ),
          ),
        ),
      );

      // When enabled: pointer down fires lightImpact
      AppHaptics.setEnabled(true);
      await tester.tap(find.text('Button'));
      await tester.pumpAndSettle();
      expect(pressed, isTrue);
      expect(hapticCalls, ['HapticFeedbackType.lightImpact']);

      // When disabled: pointer down suppresses haptic completely
      hapticCalls.clear();
      pressed = false;
      AppHaptics.setEnabled(false);
      await tester.tap(find.text('Button'));
      await tester.pumpAndSettle();
      expect(pressed, isTrue);
      expect(hapticCalls, isEmpty);
    });

    testWidgets('NeoPressable triggers haptic when enabled, suppresses when disabled', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: NeoPressable(
                onTap: () => tapped = true,
                builder: (context, t, shadow) => const Text('Pressable'),
              ),
            ),
          ),
        ),
      );

      // When enabled
      AppHaptics.setEnabled(true);
      await tester.tap(find.byType(NeoPressable));
      await tester.pumpAndSettle();
      expect(tapped, isTrue);
      expect(hapticCalls, ['HapticFeedbackType.lightImpact']);

      // When disabled
      hapticCalls.clear();
      tapped = false;
      AppHaptics.setEnabled(false);
      await tester.tap(find.byType(NeoPressable));
      await tester.pumpAndSettle();
      expect(tapped, isTrue);
      expect(hapticCalls, isEmpty);
    });
  });

  group('SettingsScreen haptic feedback option toggling', () {
    testWidgets('turning haptic feedback OFF silences all interactions entirely', (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          child: Consumer(
            builder: (context, ref, _) {
              final settings = ref.watch(appSettingsProvider);
              return _buildTestApp(
                settings: settings,
                home: const SettingsScreen(),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(AppHaptics.isEnabled, isTrue);

      // Find the switches (Haptic=0, DarkMode=1, Reminders=2)
      final switches = find.byType(NeoSwitch);
      expect(switches, findsNWidgets(3));

      // Tap the Haptic Feedback switch to turn it OFF
      hapticCalls.clear();
      await tester.tap(switches.at(0));
      await tester.pumpAndSettle();

      // Verify setting state and SharedPreferences
      expect(AppHaptics.isEnabled, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('hapticFeedback'), isFalse);
      // Turning it OFF must not fire any haptics
      expect(hapticCalls, isEmpty);

      // Interacting with the back button (NeoButton) must NOT fire haptics
      final backButton = find.byIcon(Icons.arrow_back);
      expect(backButton, findsOneWidget);
      await tester.tap(backButton);
      await tester.pumpAndSettle();
      expect(hapticCalls, isEmpty);

      // Tapping other settings rows must NOT fire haptics
      await tester.tap(find.text('New Save Reminders'));
      await tester.pumpAndSettle();
      expect(hapticCalls, isEmpty);

      // Turn haptic feedback back ON:
      // When re-enabling, setHapticFeedback fires a confirmation lightImpact
      hapticCalls.clear();
      final hapticTile = find.text('Haptic Feedback');
      await tester.tap(hapticTile);
      await tester.pumpAndSettle();

      expect(AppHaptics.isEnabled, isTrue);
      expect(prefs.getBool('hapticFeedback'), isTrue);
      expect(hapticCalls, ['HapticFeedbackType.lightImpact']);

      // Subsequent actions now produce tactile feedback again
      hapticCalls.clear();
      await tester.tap(find.text('New Save Reminders'));
      await tester.pumpAndSettle();
      expect(hapticCalls, isNotEmpty);
    });

    testWidgets('tapping Copy user ID with haptics disabled fires no haptics', (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          child: Consumer(
            builder: (context, ref, _) {
              final settings = ref.watch(appSettingsProvider);
              return _buildTestApp(
                settings: settings,
                home: const SettingsScreen(),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Disable haptics
      final switches = find.byType(NeoSwitch);
      await tester.tap(switches.at(0));
      await tester.pumpAndSettle();
      expect(AppHaptics.isEnabled, isFalse);

      hapticCalls.clear();
      final copyButton = find.text('Copy user ID');
      await tester.ensureVisible(copyButton);
      await tester.tap(copyButton);
      await tester.pumpAndSettle();
      expect(hapticCalls, isEmpty);
    });
  });
}
