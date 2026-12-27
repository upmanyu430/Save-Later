import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:html/parser.dart' as parser;
import 'package:http/http.dart' as http;
import 'package:metadata_fetch/metadata_fetch.dart';

/// Cancellation token for aborting in-flight URL resolution and metadata fetches.
class MetadataCancelToken {
  bool _isCancelled = false;
  final List<void Function()> _listeners = [];

  bool get isCancelled => _isCancelled;

  /// Registers [listener] to run when cancelled, or immediately if already cancelled.
  /// Returns a callback that unregisters [listener].
  void Function() addListener(void Function() listener) {
    if (_isCancelled) {
      listener();
      return () {};
    }
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }

  void cancel() {
    if (_isCancelled) return;
    _isCancelled = true;
    final snapshot = List<void Function()>.from(_listeners);
    _listeners.clear();
    for (final listener in snapshot) {
      listener();
    }
  }
}

class _CancelledException implements Exception {
  const _CancelledException();
}

/// Injectable interface for resolving URLs and fetching webpage metadata.
abstract class MetadataFetcher {
  Future<String> resolveFinalUrl(
    String url, {
    Duration timeout = const Duration(seconds: 4),
    MetadataCancelToken? cancelToken,
  });

  Future<Metadata?> fetchMetadata(
    String url, {
    Duration timeout = const Duration(seconds: 8),
    MetadataCancelToken? cancelToken,
  });
}

/// Default [MetadataFetcher] backed by [UrlHelper].
class UrlHelperMetadataFetcher implements MetadataFetcher {
  const UrlHelperMetadataFetcher();

  @override
  Future<String> resolveFinalUrl(
    String url, {
    Duration timeout = const Duration(seconds: 4),
    MetadataCancelToken? cancelToken,
  }) =>
      UrlHelper.resolveFinalUrl(
        url,
        timeout: timeout,
        cancelToken: cancelToken,
      );

  @override
  Future<Metadata?> fetchMetadata(
    String url, {
    Duration timeout = const Duration(seconds: 8),
    MetadataCancelToken? cancelToken,
  }) =>
      UrlHelper.fetchMetadata(
        url,
        timeout: timeout,
        cancelToken: cancelToken,
      );
}

class UrlHelper {
  // Regex matching http/https URLs or www. domains in text
  static final RegExp _urlRegex = RegExp(
    r'(https?:\/\/[^\s]+|www\.[^\s]+)',
    caseSensitive: false,
  );

  // Regex matching standalone domain-like paths (e.g. "github.com/flutter")
  static final RegExp _domainRegex = RegExp(
    r'^[a-zA-Z0-9.-]+\.(?:xn--[a-zA-Z0-9-]+|[a-zA-Z]{2,})(/[^\s]*)?$',
  );

  /// Extracts the first valid HTTP/HTTPS or www URL from [text].
  ///
  /// Strips surrounding sentence punctuation like '.', ',', '!', '?', etc.
  /// Also handles enclosing parentheses around the URL while preserving balanced parentheses.
  /// Returns null if no URL is found.
  static String? extractUrl(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;

    final match = _urlRegex.firstMatch(trimmed);
    if (match == null) {
      if (_domainRegex.hasMatch(trimmed)) {
        return trimmed.startsWith(RegExp(r'https?:\/\/', caseSensitive: false))
            ? trimmed
            : 'https://$trimmed';
      }
      return null;
    }

    String url = match.group(0)!;

    // Strip trailing punctuation: .,!?:;'">]
    url = url.replaceAll(RegExp(r'''[.,!?:;'"\]>]+$'''), '');

    // If there is an unbalanced closing parenthesis at the end (e.g., "(https://example.com)"), strip it
    while (url.endsWith(')') && '('.allMatches(url).length < ')'.allMatches(url).length) {
      url = url.substring(0, url.length - 1);
    }

    // Re-check trailing punctuation after stripping parenthesis
    url = url.replaceAll(RegExp(r'''[.,!?:;'"\]>]+$'''), '');

    if (url.startsWith(RegExp(r'www\.', caseSensitive: false))) {
      url = 'https://$url';
    }

    return url.isNotEmpty ? url : null;
  }

  /// Checks if [url] represents a valid web URL or host.
  static bool isValidUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return false;

    final normalized = trimmed.startsWith(RegExp(r'https?:\/\/', caseSensitive: false))
        ? trimmed
        : 'https://$trimmed';

    try {
      final uri = Uri.tryParse(normalized);
      if (uri == null || uri.host.isEmpty) return false;
      return uri.host == 'localhost' || uri.host.contains('.');
    } catch (_) {
      return false;
    }
  }

  /// Checks whether [urlOrHost] is a known URL shortener or sharing wrapper service.
  static bool isRedirectWrapper(String? urlOrHost) {
    if (urlOrHost == null) return false;
    final trimmed = urlOrHost.trim().toLowerCase();
    if (trimmed.isEmpty) return false;

    final uri = Uri.tryParse(trimmed.startsWith(RegExp(r'https?:\/\/', caseSensitive: false))
        ? trimmed
        : 'https://$trimmed');

    final host = uri?.host.toLowerCase() ?? trimmed;
    final path = uri?.path.toLowerCase() ?? '';

    if (host == 'share.google' ||
        path.contains('share.google') ||
        (host.endsWith('google.com') && (path.startsWith('/url') || path.startsWith('/share')))) {
      return true;
    }

    const wrappers = {
      'share.google',
      't.co',
      'bit.ly',
      'bitly.com',
      'goo.gl',
      'tinyurl.com',
      'ow.ly',
      'is.gd',
      'buff.ly',
      'ift.tt',
      'dlvr.it',
      'fb.me',
      'lnkd.in',
      'trib.al',
      'linktr.ee',
    };

    return wrappers.contains(host);
  }

  /// Resolves relative image URLs against a base URL.
  /// Handles protocol-relative URLs (`//domain.com/img.png`),
  /// root-relative URLs (`/img.png`), and path-relative URLs (`img.png`).
  static String? resolveImageUrl(String? imageUrl, String? baseUrl) {
    if (imageUrl == null) return null;
    final trimmed = imageUrl.trim();
    if (trimmed.isEmpty) return null;

    if (trimmed.startsWith('//')) {
      return 'https:$trimmed';
    }

    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;

    if (uri.hasScheme) {
      final scheme = uri.scheme.toLowerCase();
      if (scheme == 'http' || scheme == 'https') {
        return trimmed;
      }
      return null;
    }

    if (baseUrl == null || baseUrl.trim().isEmpty) {
      return null;
    }

    final cleanBase = baseUrl.trim().startsWith(RegExp(r'https?:\/\/', caseSensitive: false))
        ? baseUrl.trim()
        : 'https://${baseUrl.trim()}';

    final baseUri = Uri.tryParse(cleanBase);
    if (baseUri == null) return null;

    try {
      final resolved = baseUri.resolveUri(uri);
      final scheme = resolved.scheme.toLowerCase();
      if (scheme != 'http' && scheme != 'https') return null;
      return resolved.toString();
    } catch (_) {
      return null;
    }
  }

  /// thum.io live page-screenshot endpoint, used as an automatic preview
  /// fallback for pages whose OpenGraph image cannot be scraped (AWS WAF /
  /// Cloudflare bot challenges respond 202/403 to any client) or whose stored
  /// CDN link has expired (e.g. Instagram signed URLs).
  static String fallbackPreviewUrl(String url, {int width = 1200}) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return trimmed;
    if (isInstagramUrl(trimmed)) return '';
    return 'https://image.thum.io/get/width/$width/crop/900/noanimate/$trimmed';
  }

  /// Runs [future] with a cancellable timeout so disposing callers can abort
  /// pending timers cleanly instead of leaving uncancelled Future.timeout timers.
  static Future<T> _awaitWithTimeoutAndCancel<T>(
    Future<T> future, {
    required Duration timeout,
    MetadataCancelToken? cancelToken,
    void Function()? onAbort,
  }) {
    if (cancelToken?.isCancelled == true) {
      onAbort?.call();
      return Future.error(const _CancelledException());
    }

    final completer = Completer<T>();
    Timer? timer;
    void Function()? removeListener;

    void finishError(Object error, [StackTrace? stackTrace]) {
      if (completer.isCompleted) return;
      timer?.cancel();
      removeListener?.call();
      completer.completeError(error, stackTrace);
    }

    void finishValue(T value) {
      if (completer.isCompleted) return;
      timer?.cancel();
      removeListener?.call();
      completer.complete(value);
    }

    timer = Timer(timeout, () {
      onAbort?.call();
      finishError(TimeoutException('Operation timed out', timeout));
    });

    if (cancelToken != null) {
      removeListener = cancelToken.addListener(() {
        onAbort?.call();
        finishError(const _CancelledException());
      });
    }

    future.then(
      finishValue,
      onError: (Object error, StackTrace stackTrace) {
        finishError(error, stackTrace);
      },
    );

    return completer.future;
  }

  /// Resolves HTTP redirect chains (e.g. share.google, bit.ly, t.co) to find the canonical URL.
  /// Uses GET with automatic redirect following so services that only redirect on GET (like Google share links)
  /// are properly resolved.
  /// Falls back to the original [url] if network fails, times out, or is cancelled.
  static Future<String> resolveFinalUrl(
    String url, {
    Duration timeout = const Duration(seconds: 4),
    MetadataCancelToken? cancelToken,
  }) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return trimmed;

    if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(trimmed) &&
        !trimmed.startsWith(RegExp(r'https?:\/\/', caseSensitive: false))) {
      return trimmed;
    }

    final normalized = trimmed.startsWith(RegExp(r'https?:\/\/', caseSensitive: false))
        ? trimmed
        : 'https://$trimmed';

    if (cancelToken?.isCancelled == true) return normalized;

    final uri = Uri.tryParse(normalized);
    if (uri == null) return normalized;

    final client = http.Client();
    try {
      final request = http.Request('GET', uri)
        ..followRedirects = true
        ..maxRedirects = 5
        ..headers['User-Agent'] =
            'Mozilla/5.0 (Linux; Android 10; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

      final response = await _awaitWithTimeoutAndCancel(
        client.send(request),
        timeout: timeout,
        cancelToken: cancelToken,
        onAbort: client.close,
      );
      try {
        // Cancel the response body stream immediately so large payloads aren't downloaded.
        await _awaitWithTimeoutAndCancel(
          response.stream.listen((_) {}).cancel(),
          timeout: timeout,
          cancelToken: cancelToken,
          onAbort: client.close,
        );
      } catch (_) {}

      if (response case http.BaseResponseWithUrl(url: final finalUri)) {
        final resolved = finalUri.hasScheme ? finalUri : uri.resolveUri(finalUri);
        return resolved.toString();
      }
      return (response.request?.url ?? uri).toString();
    } catch (_) {
      return normalized;
    } finally {
      client.close();
    }
  }

  /// Returns true when [host] belongs to Instagram.
  static bool isInstagramHost(String host) {
    final normalized = host.trim().toLowerCase();
    return normalized == 'instagram.com' ||
        normalized.endsWith('.instagram.com');
  }

  /// Returns true when [url] points to an Instagram host.
  static bool isInstagramUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return false;
    final normalized =
        trimmed.startsWith(RegExp(r'https?:\/\/', caseSensitive: false))
            ? trimmed
            : 'https://$trimmed';
    final uri = Uri.tryParse(normalized);
    if (uri == null) return false;
    return isInstagramHost(uri.host);
  }

  /// Cleans Instagram's `og:title` (e.g. `Author on Instagram: "Caption #tag"`)
  /// into a readable headline describing the post itself.
  static String? cleanInstagramTitle(String? rawTitle) {
    if (rawTitle == null) return null;
    var text = rawTitle.trim();
    if (text.isEmpty || text.toLowerCase() == 'instagram') return null;

    // Unwrap `<Author> on Instagram: "<caption>"` (straight or curly quotes).
    final onIgMatch = RegExp(
      r'^.+?\s+on\s+Instagram:\s*["“]([\s\S]*?)["”]\.?\s*$',
      caseSensitive: false,
    ).firstMatch(text);
    if (onIgMatch != null) {
      text = onIgMatch.group(1)?.trim() ?? text;
    } else {
      // Unwrap unquoted `<Author> on Instagram: <caption>`.
      final unquotedMatch = RegExp(
        r'^.+?\s+on\s+Instagram:\s*(.+)$',
        caseSensitive: false,
        dotAll: true,
      ).firstMatch(text);
      if (unquotedMatch != null) {
        text = unquotedMatch.group(1)?.trim() ?? text;
      }
    }

    // Collapse internal newlines/runs of whitespace into single spaces.
    text = text.replaceAll(RegExp(r'\s+'), ' ').trim();

    // Strip a trailing block of hashtags when meaningful caption text precedes it.
    final withoutTrailingTags =
        text.replaceFirst(RegExp(r'(?:\s*#[\w.]+)+\s*$'), '').trim();
    if (withoutTrailingTags.isNotEmpty) {
      text = withoutTrailingTags;
    }

    if (text.isEmpty || text.toLowerCase() == 'instagram') return null;
    return text;
  }

  /// Fetches webpage metadata (title, description, image) using realistic browser headers
  /// to avoid 403 Forbidden responses from protected websites (e.g., Microsoft Store, Cloudflare, etc.).
  static Future<Metadata?> fetchMetadata(
    String url, {
    Duration timeout = const Duration(seconds: 8),
    MetadataCancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled == true) return null;

    final cleanUrl = extractUrl(url) ?? url.trim();
    if (!isValidUrl(cleanUrl)) return null;

    final targetUri = Uri.tryParse(cleanUrl.startsWith(RegExp(r'https?:\/\/', caseSensitive: false))
        ? cleanUrl
        : 'https://$cleanUrl');
    if (targetUri == null) return null;

    final isInstagram = isInstagramHost(targetUri.host);
    final headers = {
      'User-Agent': isInstagram
          ? 'facebookexternalhit/1.1'
          : 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36',
      'Accept':
          'text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,image/apng,*/*;q=0.8',
      'Accept-Language': 'en-US,en;q=0.9',
    };

    const maxMetadataBytes = 512 * 1024;
    final client = http.Client();
    try {
      final request = http.Request('GET', targetUri)..headers.addAll(headers);
      final streamedResponse = await _awaitWithTimeoutAndCancel(
        client.send(request),
        timeout: timeout,
        cancelToken: cancelToken,
        onAbort: client.close,
      );
      if (streamedResponse.statusCode == 200) {
        final contentType =
            streamedResponse.headers['content-type']?.toLowerCase() ?? '';
        if (contentType.isNotEmpty &&
            !contentType.contains('html') &&
            !contentType.contains('xml') &&
            !contentType.startsWith('text/')) {
          return null;
        }

        final builder = BytesBuilder(copy: false);
        Future<List<int>> readCappedBytes() async {
          await for (final chunk in streamedResponse.stream) {
            if (cancelToken?.isCancelled == true) {
              throw const _CancelledException();
            }
            final remaining = maxMetadataBytes - builder.length;
            if (remaining <= 0) break;
            if (chunk.length <= remaining) {
              builder.add(chunk);
            } else {
              builder.add(chunk.sublist(0, remaining));
              break;
            }
          }
          return builder.takeBytes();
        }

        final bytes = await _awaitWithTimeoutAndCancel(
          readCappedBytes(),
          timeout: timeout,
          cancelToken: cancelToken,
          onAbort: client.close,
        );
        final document = parser.parse(utf8.decode(bytes, allowMalformed: true));
        final data = MetadataParser.parse(document, url: targetUri.toString());

        // Check additional meta tags for image if OpenGraph / TwitterCard missed it:
        if (data.image == null || data.image!.trim().isEmpty) {
          final ogSecure = document.querySelector('meta[property="og:image:secure_url"]')?.attributes['content'];
          final twitterSrc = document.querySelector('meta[name="twitter:image:src"]')?.attributes['content'];
          final linkImg = document.querySelector('link[rel="image_src"]')?.attributes['href'];
          final linkIcon = document.querySelector('link[rel="apple-touch-icon"]')?.attributes['href'] ??
              document.querySelector('link[rel="icon"]')?.attributes['href'];
          final fallbackImg = ogSecure ?? twitterSrc ?? linkImg ?? linkIcon;
          if (fallbackImg != null && fallbackImg.trim().isNotEmpty) {
            data.image = resolveImageUrl(fallbackImg, targetUri.toString());
          }
        }

        // Check title fallback if empty or just generic "Instagram"
        final isGenericInstagram = isInstagram &&
            (data.title == null ||
                data.title!.trim().isEmpty ||
                data.title!.trim().toLowerCase() == 'instagram');
        if (data.title == null ||
            data.title!.trim().isEmpty ||
            isGenericInstagram) {
          final ogTitle = document.querySelector('meta[property="og:title"]')?.attributes['content'];
          final twitterTitle = document.querySelector('meta[name="twitter:title"]')?.attributes['content'];
          data.title = ogTitle ?? twitterTitle ?? document.querySelector('title')?.text.trim();
        }
        if (isInstagram) {
          final cleaned = cleanInstagramTitle(data.title);
          if (cleaned != null) {
            data.title = cleaned;
          } else {
            // Fall back to caption text inside og:description if og:title was generic.
            final ogDesc = document.querySelector('meta[property="og:description"]')?.attributes['content'];
            final descCaption = cleanInstagramTitle(ogDesc);
            if (descCaption != null) {
              data.title = descCaption;
            }
          }
        }

        // Check description fallback
        if (data.description == null || data.description!.trim().isEmpty) {
          final ogDesc = document.querySelector('meta[property="og:description"]')?.attributes['content'];
          final twitterDesc = document.querySelector('meta[name="twitter:description"]')?.attributes['content'];
          final metaDesc = document.querySelector('meta[name="description"]')?.attributes['content'];
          data.description = ogDesc ?? twitterDesc ?? metaDesc;
        }

        if (data.image != null) {
          data.image = resolveImageUrl(data.image, targetUri.toString());
        }

        return data;
      }
    } catch (e) {
      if (e is _CancelledException || cancelToken?.isCancelled == true) {
        return null;
      }
      return null;
    } finally {
      client.close();
    }

    return null;
  }
}
