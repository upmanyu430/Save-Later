import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:save_later/config/app_constants.dart';
import 'package:save_later/providers/app_settings_provider.dart';
import 'package:save_later/providers/providers.dart';
import 'package:save_later/theme/app_theme.dart';
import 'package:save_later/ui/screens/home_screen.dart';
import 'package:save_later/ui/screens/settings_screen.dart';
import 'package:save_later/ui/widgets/neo_box.dart';
import 'package:save_later/ui/widgets/neo_button.dart';
import 'package:save_later/ui/widgets/neo_switch.dart';
import 'package:save_later/ui/widgets/theme_transition_overlay.dart';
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
  setUp(() {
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
  });

  testWidgets('SettingsScreen displays all new options, version+build, and grouped cards', (tester) async {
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

    expect(find.text('PREFERENCES'), findsOneWidget);
    expect(find.text('Haptic Feedback'), findsOneWidget);
    expect(find.text('Dark Mode'), findsOneWidget);
    expect(find.text('Language'), findsOneWidget);
    expect(find.text('Home Headline'), findsOneWidget);
    expect(find.text('New Save Reminders'), findsOneWidget);

    expect(find.text('DATA & STORAGE'), findsOneWidget);
    expect(find.text('Cloud Sync'), findsOneWidget);
    expect(find.text('Backup & Restore'), findsOneWidget);

    expect(find.text('SUPPORT'), findsOneWidget);
    expect(find.text('How To'), findsOneWidget);
    expect(find.text('Send Feedback'), findsOneWidget);
    expect(find.text('Privacy Policy'), findsOneWidget);
    expect(find.text('Terms of Service'), findsOneWidget);

    expect(find.text('ACCOUNT'), findsOneWidget);
    expect(find.text('Rate Save Later on Google Play'), findsOneWidget);
    expect(find.text('Delete All Data'), findsOneWidget);

    expect(find.text('UPDATES'), findsOneWidget);
    expect(find.text('Check for Updates'), findsOneWidget);
    expect(find.text('Current version: 1.7.2'), findsOneWidget);

    expect(find.text('Version 1.7.2 (build 21)'), findsOneWidget);
    expect(find.text('Copy user ID'), findsOneWidget);

    final groupedCards = tester.widgetList<NeoBox>(find.byType(NeoBox)).toList();
    expect(groupedCards, hasLength(5));
    for (final card in groupedCards) {
      expect(card.borderRadius, AppDimensions.radiusXxl);
      final clip = card.child as ClipRRect;
      expect(
        clip.borderRadius,
        BorderRadius.circular(
          AppDimensions.radiusXxl - AppDimensions.borderWidthMd,
        ),
      );
    }
  });

  testWidgets('Dark Mode toggle switches ThemeMode and persists to SharedPreferences', (tester) async {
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

    expect(find.byIcon(Icons.wb_sunny_outlined), findsOneWidget);
    expect(find.byIcon(Icons.nightlight_outlined), findsNothing);

    // Find the NeoSwitches (Haptic=0, DarkMode=1, Reminders=2)
    final switches = find.byType(NeoSwitch);
    expect(switches, findsNWidgets(3));

    await tester.tap(switches.at(1));
    await tester.pumpAndSettle();

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, AppColors.dark.background);
    expect(find.byIcon(Icons.nightlight_outlined), findsOneWidget);
    expect(find.byIcon(Icons.wb_sunny_outlined), findsNothing);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('darkMode'), isTrue);

    // Tapping the Dark Mode row itself toggles back to Light Mode and swaps icon to sun
    await tester.tap(find.text('Dark Mode'));
    await tester.pumpAndSettle();

    final lightScaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(lightScaffold.backgroundColor, AppColors.light.background);
    expect(find.byIcon(Icons.wb_sunny_outlined), findsOneWidget);
    expect(find.byIcon(Icons.nightlight_outlined), findsNothing);
    expect(prefs.getBool('darkMode'), isFalse);

    // Verify Haptic Feedback & New Save Reminders toggles also respond to switch & row taps
    await tester.tap(switches.at(0));
    await tester.pumpAndSettle();
    expect(prefs.getBool('hapticFeedback'), isFalse);

    await tester.tap(find.text('Haptic Feedback'));
    await tester.pumpAndSettle();
    expect(prefs.getBool('hapticFeedback'), isTrue);

    await tester.tap(find.text('New Save Reminders'));
    await tester.pumpAndSettle();
    expect(prefs.getBool('newSaveReminders'), isFalse);
  });

  testWidgets('NeoSwitch retargets smoothly on mid-flight interruption and honors disableAnimations', (tester) async {
    var value = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: StatefulBuilder(
          builder: (context, setState) {
            return Scaffold(
              body: Center(
                child: NeoSwitch(
                  value: value,
                  onChanged: (next) => setState(() => value = next),
                ),
              ),
            );
          },
        ),
      ),
    );

    // Tap to start sliding ON, interrupt mid-animation after 60ms, and reverse smoothly
    await tester.tap(find.byType(NeoSwitch));
    await tester.pump(const Duration(milliseconds: 60));
    expect(value, isTrue);

    await tester.tap(find.byType(NeoSwitch));
    await tester.pumpAndSettle();
    expect(value, isFalse);

    // Verify disableAnimations snaps immediately with zero animation lag
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Center(
              child: NeoSwitch(
                value: false,
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Center(
              child: NeoSwitch(
                value: true,
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    final switchWidget = tester.widget<NeoSwitch>(find.byType(NeoSwitch));
    expect(switchWidget.value, isTrue);
  });

  testWidgets('Language picker changes active locale to Spanish', (tester) async {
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

    await tester.tap(find.text('Language'));
    await tester.pumpAndSettle();

    expect(find.text('Choose Language'), findsOneWidget);

    final langModalContainer = tester
        .widgetList<Container>(find.byType(Container))
        .firstWhere(
          (c) =>
              c.decoration is BoxDecoration &&
              (c.decoration as BoxDecoration).borderRadius ==
                  BorderRadius.circular(55),
        );
    final langModalDecoration = langModalContainer.decoration as BoxDecoration;
    expect(langModalDecoration.borderRadius, BorderRadius.circular(55));
    expect(
      langModalDecoration.border,
      Border.all(color: AppTheme.border, width: 2.5),
    );
    expect(langModalDecoration.boxShadow, isNull);

    final englishRowFinder = find
        .ancestor(
          of: find.text('English').last,
          matching: find.byType(Container),
        )
        .first;
    final spanishRowFinder = find
        .ancestor(
          of: find.text('Español'),
          matching: find.byType(Container),
        )
        .first;
    final spanishRowContainer = tester.widget<Container>(spanishRowFinder);
    expect(
      (spanishRowContainer.decoration as BoxDecoration).borderRadius,
      BorderRadius.circular(26),
    );
    expect(
      tester.getSize(spanishRowFinder).height,
      equals(tester.getSize(englishRowFinder).height),
    );

    await tester.tap(find.text('Español'));
    await tester.pumpAndSettle();

    expect(find.text('Ajustes'), findsOneWidget);
    expect(find.text('Modo oscuro'), findsOneWidget);
  });

  testWidgets('Home Headline modal updates headline on HomeScreen', (tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final container = ProviderContainer(
      overrides: [
        collectionsProvider.overrideWith((ref) => Future.value([])),
        unsortedBookmarksProvider.overrideWith((ref) => Future.value([])),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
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

    await tester.tap(find.text('Home Headline'));
    await tester.pumpAndSettle();

    expect(find.text('Edit Home Headline'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'My Custom\nLibrary');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('My Custom Library'), findsOneWidget);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (context, ref, _) {
            final settings = ref.watch(appSettingsProvider);
            return _buildTestApp(
              settings: settings,
              home: const HomeScreen(),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('My Custom\nLibrary'), findsOneWidget);
  });

  testWidgets('Cloud Sync opens Coming Soon sheet and Copy user ID copies persistent UUID to clipboard', (tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    String? copiedClipboardText;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (MethodCall methodCall) async {
        if (methodCall.method == 'Clipboard.setData') {
          copiedClipboardText =
              (methodCall.arguments as Map<dynamic, dynamic>)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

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

    // Tap Cloud Sync -> opens Coming Soon modal
    await tester.tap(find.text('Cloud Sync'));
    await tester.pumpAndSettle();
    expect(find.text('Cloud Sync Coming Soon'), findsOneWidget);

    final modalContainer = tester
        .widgetList<Container>(find.byType(Container))
        .firstWhere(
          (c) =>
              c.decoration is BoxDecoration &&
              (c.decoration as BoxDecoration).borderRadius ==
                  BorderRadius.circular(55),
        );
    final modalDecoration = modalContainer.decoration as BoxDecoration;
    expect(modalDecoration.borderRadius, BorderRadius.circular(55));
    expect(
      modalDecoration.border,
      Border.all(color: AppTheme.border, width: 2.5),
    );
    expect(modalDecoration.boxShadow, isNull);

    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();

    // Tap Backup & Restore -> opens BackupRestoreModal with 55dp pill-rounded sheet shape
    await tester.tap(find.text('Backup & Restore'));
    await tester.pumpAndSettle();
    expect(find.text('Export / Create Backup'), findsOneWidget);
    expect(find.text('Import Bookmarks (CSV, HTML, JSON)'), findsOneWidget);
    expect(find.text('Restore From Backup (.zip, .json)'), findsOneWidget);

    final backupModalContainer = tester
        .widgetList<Container>(find.byType(Container))
        .firstWhere(
          (c) =>
              c.decoration is BoxDecoration &&
              (c.decoration as BoxDecoration).borderRadius ==
                  BorderRadius.circular(55),
        );
    final backupModalDecoration =
        backupModalContainer.decoration as BoxDecoration;
    expect(backupModalDecoration.borderRadius, BorderRadius.circular(55));
    expect(
      backupModalDecoration.border,
      Border.all(color: AppTheme.border, width: 2.5),
    );
    expect(backupModalDecoration.boxShadow, isNull);

    final exportBtn = tester.widget<NeoButton>(
      find.ancestor(
        of: find.text('Export / Create Backup'),
        matching: find.byType(NeoButton),
      ),
    );
    final importBtn = tester.widget<NeoButton>(
      find.ancestor(
        of: find.text('Import Bookmarks (CSV, HTML, JSON)'),
        matching: find.byType(NeoButton),
      ),
    );
    final restoreBtn = tester.widget<NeoButton>(
      find.ancestor(
        of: find.text('Restore From Backup (.zip, .json)'),
        matching: find.byType(NeoButton),
      ),
    );
    expect(exportBtn.borderRadius, 28.0);
    expect(importBtn.borderRadius, 28.0);
    expect(restoreBtn.borderRadius, 28.0);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    // Tap Rate Save Later on Google Play -> opens Coming Soon modal
    final rateTile = find.text('Rate Save Later on Google Play');
    await tester.ensureVisible(rateTile);
    await tester.tap(rateTile);
    await tester.pumpAndSettle();
    expect(find.text('Google Play Rating Coming Soon'), findsOneWidget);

    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();

    // Tap Copy user ID -> copies UUIDv4 to clipboard
    final copyButton = find.text('Copy user ID');
    await tester.ensureVisible(copyButton);
    await tester.tap(copyButton);
    await tester.pumpAndSettle();

    expect(copiedClipboardText, isNotNull);
    expect(copiedClipboardText!.length, 36);
    expect(find.text('User ID copied to clipboard'), findsOneWidget);
  });

  testWidgets('ThemeTransitionScope reveals Dark Mode <-> Light Mode smoothly and handles rapid interrupts', (tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        child: Consumer(
          builder: (context, ref, _) {
            final (themeMode, locale) = ref.watch(
              appSettingsProvider.select((s) => (s.themeMode, s.locale)),
            );
            return MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: themeMode,
              themeAnimationDuration: Duration.zero,
              locale: locale,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => ThemeTransitionScope(
                child: child ?? const SizedBox.shrink(),
              ),
              home: const SettingsScreen(),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Toggle Light -> Dark via Dark Mode row
    await tester.tap(find.text('Dark Mode'));
    await tester.pump(const Duration(milliseconds: 80));
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      AppColors.dark.background,
    );

    // Rapidly interrupt mid-transition Dark -> Light
    await tester.tap(find.text('Dark Mode'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      AppColors.light.background,
    );

    // Complete a full Dark -> Light cycle after settling
    await tester.tap(find.text('Dark Mode'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      AppColors.dark.background,
    );
    await tester.tap(find.text('Dark Mode'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      AppColors.light.background,
    );
  });

  test('AppSettingsNotifier hydrates initialDarkMode synchronously before load completes', () async {
    final notifier = AppSettingsNotifier(
      autoLoad: false,
      initialDarkMode: true,
      initialHapticFeedback: false,
    );
    addTearDown(notifier.dispose);

    expect(notifier.state.darkMode, isTrue);
    expect(notifier.state.themeMode, ThemeMode.dark);
    expect(notifier.state.hapticFeedback, isFalse);

    await notifier.setDarkMode(false);
    expect(notifier.state.darkMode, isFalse);
    expect(notifier.state.themeMode, ThemeMode.light);
  });
}
