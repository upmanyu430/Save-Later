import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:save_later/services/app_update_service.dart';
import 'package:save_later/theme/app_theme.dart';
import 'package:save_later/ui/widgets/app_update_modal.dart';

Widget _wrapModal(AppUpdateService service, {String currentVersion = '1.0.0'}) {
  return MaterialApp(
    theme: AppTheme.lightTheme,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: AppUpdateModal(
        currentVersion: currentVersion,
        updateService: service,
      ),
    ),
  );
}

void main() {
  setUp(() {
    dotenv.loadFromString(envString: 'APP_NAME=Save Later\n');
  });

  testWidgets('AppUpdateModal checking state has same height as up-to-date state', (tester) async {
    final completer = Completer<http.Response>();
    final client = MockClient((_) => completer.future);

    await tester.pumpWidget(_wrapModal(AppUpdateService(client: client)));
    await tester.pump();

    expect(find.text('Checking for updates...'), findsOneWidget);
    final checkingSize = tester.getSize(find.byType(AppUpdateModal));

    completer.complete(
      http.Response(
        jsonEncode({
          'tag_name': 'v1.0.0',
          'name': 'v1.0.0',
          'body': '',
          'html_url': 'https://github.com/upmanyu430/Save-Later/releases/tag/v1.0.0',
          'assets': [],
        }),
        200,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text("You're up to date!"), findsOneWidget);
    final upToDateSize = tester.getSize(find.byType(AppUpdateModal));

    expect(checkingSize.height, upToDateSize.height);
  });

  testWidgets('AppUpdateModal shows up-to-date state when already on latest', (tester) async {
    final client = MockClient((_) async {
      return http.Response(
        jsonEncode({
          'tag_name': 'v1.0.0',
          'name': 'v1.0.0',
          'body': '',
          'html_url': 'https://github.com/upmanyu430/Save-Later/releases/tag/v1.0.0',
          'assets': [],
        }),
        200,
      );
    });

    await tester.pumpWidget(_wrapModal(AppUpdateService(client: client)));
    await tester.pumpAndSettle();

    expect(find.text("You're up to date!"), findsOneWidget);
    expect(find.text('Save Later 1.0.0 is the latest version available.'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
  });

  testWidgets('AppUpdateModal shows update available with release notes', (tester) async {
    final client = MockClient((_) async {
      return http.Response(
        jsonEncode({
          'tag_name': 'v1.1.0',
          'name': 'v1.1.0',
          'body': 'Faster metadata fetching',
          'html_url': 'https://github.com/upmanyu430/Save-Later/releases/tag/v1.1.0',
          'assets': [
            {
              'name': 'save-later-v1.1.0.apk',
              'browser_download_url': 'https://example.com/app.apk',
              'size': 10485760,
            },
          ],
        }),
        200,
      );
    });

    await tester.pumpWidget(_wrapModal(AppUpdateService(client: client)));
    await tester.pumpAndSettle();

    expect(find.text('Update Available'), findsOneWidget);
    expect(find.text('Faster metadata fetching'), findsOneWidget);
  });

  testWidgets('AppUpdateModal shows error and Retry button when check fails', (tester) async {
    final client = MockClient((_) async => http.Response('Server Error', 500));

    await tester.pumpWidget(_wrapModal(AppUpdateService(client: client)));
    await tester.pumpAndSettle();

    expect(
      find.text('Could not check for updates. Please check your internet connection and try again.'),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
  });
}
