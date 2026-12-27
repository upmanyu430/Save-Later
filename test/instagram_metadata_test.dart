import 'package:flutter_test/flutter_test.dart';
import 'package:save_later/utils/url_helper.dart';

void main() {
  group('UrlHelper Instagram helpers', () {
    test('isInstagramHost matches Instagram hosts only', () {
      expect(UrlHelper.isInstagramHost('instagram.com'), isTrue);
      expect(UrlHelper.isInstagramHost('www.instagram.com'), isTrue);
      expect(UrlHelper.isInstagramHost('m.instagram.com'), isTrue);
      expect(UrlHelper.isInstagramHost('INSTAGRAM.COM'), isTrue);
      expect(UrlHelper.isInstagramHost('notinstagram.com'), isFalse);
      expect(UrlHelper.isInstagramHost('example.com'), isFalse);
    });

    test('cleanInstagramTitle unwraps author prefix, quotes, and trailing hashtags', () {
      const raw =
          'Lalit singh on Instagram: "AI does have its upsides, and gamers are already benefiting from them. Take AI-assisted reverse engineering, for example.#nvidia #amd #playstation #gamingsetup #pcbuild"';
      expect(
        UrlHelper.cleanInstagramTitle(raw),
        'AI does have its upsides, and gamers are already benefiting from them. Take AI-assisted reverse engineering, for example.',
      );
    });

    test('cleanInstagramTitle returns null for generic Instagram title', () {
      expect(UrlHelper.cleanInstagramTitle('Instagram'), isNull);
      expect(UrlHelper.cleanInstagramTitle('  instagram  '), isNull);
      expect(UrlHelper.cleanInstagramTitle(''), isNull);
      expect(UrlHelper.cleanInstagramTitle(null), isNull);
    });

    test('cleanInstagramTitle handles curly quotes and collapses whitespace', () {
      const raw = 'Creator on Instagram: “Line one\n\n   line two   #tag1 #tag2”';
      expect(
        UrlHelper.cleanInstagramTitle(raw),
        'Line one line two',
      );
    });

    test('isInstagramUrl matches Instagram URLs only', () {
      expect(UrlHelper.isInstagramUrl('https://www.instagram.com/reel/abc/'), isTrue);
      expect(UrlHelper.isInstagramUrl('instagram.com/p/xyz'), isTrue);
      expect(UrlHelper.isInstagramUrl('https://example.com'), isFalse);
      expect(UrlHelper.isInstagramUrl(''), isFalse);
    });

    test('fallbackPreviewUrl skips thum.io for Instagram URLs', () {
      expect(
        UrlHelper.fallbackPreviewUrl('https://www.instagram.com/reel/DhTglSEhP81/'),
        isEmpty,
      );
    });

    test('cleanInstagramTitle preserves hashtag-only caption', () {
      const raw = 'Creator on Instagram: "#photography #sunset"';
      expect(
        UrlHelper.cleanInstagramTitle(raw),
        '#photography #sunset',
      );
    });
  });
}
