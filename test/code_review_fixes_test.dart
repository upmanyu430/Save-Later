import 'package:flutter_test/flutter_test.dart';
import 'package:save_later/config/app_config.dart';
import 'package:save_later/services/thumbnail_cache_service.dart';
import 'package:save_later/utils/tag_helper.dart';
import 'package:save_later/utils/url_helper.dart';
import 'package:save_later/utils/url_launcher.dart';

void main() {
  group('Code review regression tests', () {
    test('AppConfig returns safe defaults when dotenv is not initialized', () {
      expect(AppConfig.appName, 'Save Later');
      expect(AppConfig.supportEmail, isNotEmpty);
      expect(AppConfig.githubRepo, isNotEmpty);
    });

    test('openUrl rejects non-allowlisted URI schemes', () async {
      expect(await openUrl('javascript:alert(1)'), isFalse);
      expect(await openUrl('file:///etc/passwd'), isFalse);
      expect(await openUrl('data:text/html,<script>alert(1)</script>'), isFalse);
    });

    test('UrlHelper.resolveImageUrl rejects non-HTTP(S) schemes', () {
      expect(
        UrlHelper.resolveImageUrl('javascript:alert(1)', 'https://example.com'),
        isNull,
      );
      expect(
        UrlHelper.resolveImageUrl('data:image/png;base64,AAA', 'https://example.com'),
        isNull,
      );
      expect(
        UrlHelper.resolveImageUrl('file:///tmp/x.png', 'https://example.com'),
        isNull,
      );
      expect(
        UrlHelper.resolveImageUrl('/img/logo.png', 'https://example.com/page'),
        'https://example.com/img/logo.png',
      );
    });

    test('UrlHelper.extractUrl strips trailing > and supports punycode TLDs', () {
      expect(
        UrlHelper.extractUrl('<https://example.com/path>'),
        'https://example.com/path',
      );
      expect(
        UrlHelper.extractUrl('example.xn--p1ai/test'),
        'https://example.xn--p1ai/test',
      );
    });

    test('TagHelper.normalize preserves C# vs C and strips leading #', () {
      expect(TagHelper.isDuplicate('C#', ['C']), isFalse);
      expect(TagHelper.normalize('#Flutter'), 'flutter');
      expect(TagHelper.normalize('C#'), 'c#');
    });

    test('ThumbnailCacheService.cacheKeyForUrl always produces 16 hex chars', () {
      final urls = [
        'https://example.com',
        'https://example.com/1',
        'https://example.com/2',
        'https://flutter.dev/docs',
        'https://github.com/upmanyu430/Save-Later',
      ];
      for (final url in urls) {
        final key = ThumbnailCacheService.cacheKeyForUrl(url);
        expect(key, matches(RegExp(r'^[0-9a-f]{16}$')));
      }
    });
  });
}
