import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:save_later/services/app_update_service.dart';

void main() {
  group('AppUpdateService.isNewerVersion', () {
    test('detects newer major, minor, and patch versions', () {
      expect(AppUpdateService.isNewerVersion('v1.0.1', '1.0.0'), isTrue);
      expect(AppUpdateService.isNewerVersion('v1.1.0', '1.0.9'), isTrue);
      expect(AppUpdateService.isNewerVersion('2.0.0', '1.9.9'), isTrue);
      expect(AppUpdateService.isNewerVersion('1.10.0', '1.2.0'), isTrue);
    });

    test('returns false for equal or older versions', () {
      expect(AppUpdateService.isNewerVersion('v1.0.0', '1.0.0'), isFalse);
      expect(AppUpdateService.isNewerVersion('v1.0.0+5', '1.0.0'), isFalse);
      expect(AppUpdateService.isNewerVersion('1.0.0', '1.0.1'), isFalse);
      expect(AppUpdateService.isNewerVersion('1.2.0', '1.10.0'), isFalse);
    });
  });

  group('AppUpdateService.checkForUpdate', () {
    test('parses latest GitHub release and detects available update', () async {
      final client = MockClient((request) async {
        expect(
          request.url.toString(),
          'https://api.github.com/repos/upmanyu430/Save-Later/releases/latest',
        );
        return http.Response(
          jsonEncode({
            'tag_name': 'v1.2.0',
            'name': 'Save Later v1.2.0',
            'body': '- Added in-app updates',
            'html_url': 'https://github.com/upmanyu430/Save-Later/releases/tag/v1.2.0',
            'assets': [
              {
                'name': 'save-later-v1.2.0.apk',
                'browser_download_url':
                    'https://github.com/upmanyu430/Save-Later/releases/download/v1.2.0/save-later-v1.2.0.apk',
                'size': 12345678,
              },
            ],
          }),
          200,
        );
      });

      final service = AppUpdateService(client: client);
      final result = await service.checkForUpdate(
        currentVersion: '1.0.0',
        githubRepo: 'upmanyu430/Save-Later',
      );

      expect(result.hasUpdate, isTrue);
      expect(result.currentVersion, '1.0.0');
      expect(result.release.version, '1.2.0');
      expect(result.release.apkFileName, 'save-later-v1.2.0.apk');
      expect(result.release.apkSizeBytes, 12345678);
      expect(result.release.releaseNotes, '- Added in-app updates');
    });

    test('throws AppUpdateException on HTTP error', () async {
      final client = MockClient((_) async => http.Response('Not Found', 404));
      final service = AppUpdateService(client: client);

      expect(
        () => service.checkForUpdate(
          currentVersion: '1.0.0',
          githubRepo: 'upmanyu430/Save-Later',
        ),
        throwsA(
          isA<AppUpdateException>().having(
            (e) => e.type,
            'type',
            AppUpdateErrorType.network,
          ),
        ),
      );
    });
  });

  group('AppUpdateService.downloadApk', () {
    test('streams APK to temp updates directory and reports progress', () async {
      final tempDir = await Directory.systemTemp.createTemp('save_later_update_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final payload = List<int>.generate(1024, (i) => i % 256);
      final client = MockClient.streaming((request, _) async {
        return http.StreamedResponse(
          Stream.fromIterable([payload.sublist(0, 512), payload.sublist(512)]),
          200,
          contentLength: payload.length,
        );
      });

      final service = AppUpdateService(
        client: client,
        tempDirectoryProvider: () async => tempDir,
      );

      final progressEvents = <(int, int)>[];
      final file = await service.downloadApk(
        release: const AppUpdateRelease(
          tagName: 'v1.2.0',
          version: '1.2.0',
          name: 'v1.2.0',
          releaseNotes: '',
          htmlUrl: '',
          apkDownloadUrl: 'https://example.com/save-later-v1.2.0.apk',
          apkFileName: 'save-later-v1.2.0.apk',
          apkSizeBytes: 1024,
        ),
        onProgress: (received, total) => progressEvents.add((received, total)),
      );

      expect(await file.exists(), isTrue);
      expect(await file.readAsBytes(), payload);
      expect(progressEvents, [(512, 1024), (1024, 1024)]);
    });
  });
}
