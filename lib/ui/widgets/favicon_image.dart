import 'dart:io';
import 'package:flutter/material.dart';
import '../../services/thumbnail_cache_service.dart';
import '../../theme/app_theme.dart';

class FaviconImage extends StatefulWidget {
  final String? domain;
  final String? url;
  final double size;
  final double borderRadius;
  final Color? fallbackColor;
  final Widget? fallback;

  const FaviconImage({
    super.key,
    this.domain,
    this.url,
    this.size = 22.0,
    this.borderRadius = 4.0,
    this.fallbackColor,
    this.fallback,
  });

  @override
  State<FaviconImage> createState() => _FaviconImageState();
}

class _FaviconImageState extends State<FaviconImage> {
  static const int _maxCacheEntries = 256;
  static final Map<String, int> _resolvedServiceCache = <String, int>{};

  int _serviceIndex = 0;
  String? _currentDomain;
  File? _resolvedFile;
  String? _resolvingUrl;
  bool _useNetworkFallback = false;

  ThumbnailCacheService get _cache => ThumbnailCacheService.instance;

  static void _recordServiceIndex(String domain, int index) {
    _resolvedServiceCache.remove(domain);
    _resolvedServiceCache[domain] = index;
    if (_resolvedServiceCache.length > _maxCacheEntries) {
      _resolvedServiceCache.remove(_resolvedServiceCache.keys.first);
    }
  }

  static String? cleanDomain(String? domain, String? url) {
    if (domain != null && domain.trim().isNotEmpty) {
      var d = domain.trim().toLowerCase();
      if (d.startsWith('https://')) d = d.substring(8);
      if (d.startsWith('http://')) d = d.substring(7);
      if (d.contains('/')) d = d.split('/')[0];
      if (d.contains(':')) d = d.split(':')[0];
      if (d.isNotEmpty) return d;
    }
    if (url != null && url.trim().isNotEmpty) {
      final clean = url.trim().startsWith('http://') || url.trim().startsWith('https://')
          ? url.trim()
          : 'https://${url.trim()}';
      try {
        final uri = Uri.parse(clean);
        if (uri.host.isNotEmpty) return uri.host.toLowerCase();
      } catch (_) {}
    }
    return null;
  }

  List<String> _getFaviconUrls(String domain) {
    String? rootDomain;
    final parts = domain.split('.');
    if (parts.length > 2) {
      rootDomain = parts.sublist(parts.length - 2).join('.');
    }

    final urls = <String>[
      'https://t3.gstatic.com/faviconV2?client=SOCIAL&type=FAVICON&fallback_opts=TYPE,SIZE,URL&url=https://$domain&size=128',
      'https://icons.duckduckgo.com/ip3/$domain.ico',
      'https://www.google.com/s2/favicons?domain=$domain&sz=128',
    ];

    if (rootDomain != null && rootDomain.isNotEmpty) {
      urls.add('https://t3.gstatic.com/faviconV2?client=SOCIAL&type=FAVICON&fallback_opts=TYPE,SIZE,URL&url=https://$rootDomain&size=128');
      urls.add('https://www.google.com/s2/favicons?domain=$rootDomain&sz=128');
    }

    urls.add('https://$domain/favicon.ico');
    return urls;
  }

  @override
  Widget build(BuildContext context) {
    final domain = cleanDomain(widget.domain, widget.url);
    if (domain != _currentDomain) {
      _currentDomain = domain;
      _serviceIndex = domain != null ? (_resolvedServiceCache[domain] ?? 0) : 0;
      _resolvedFile = null;
      _resolvingUrl = null;
      _useNetworkFallback = false;
    }

    final defaultFallback = widget.fallback ??
        Icon(
          Icons.public,
          size: widget.size,
          color: widget.fallbackColor ?? context.appColors.textPrimary,
        );

    if (domain == null || domain.isEmpty) {
      return defaultFallback;
    }

    final urls = _getFaviconUrls(domain);
    if (_serviceIndex >= urls.length) {
      return defaultFallback;
    }

    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheSize = (widget.size * dpr).round().clamp(24, 128);
    final targetUrl = urls[_serviceIndex];
    final cachedFile = _resolvedFile ?? _cache.getCachedFileSync(targetUrl);

    void advanceService() {
      final nextIndex = _serviceIndex + 1;
      _recordServiceIndex(domain, nextIndex);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _serviceIndex < urls.length) {
          setState(() {
            _serviceIndex = nextIndex;
            _resolvedFile = null;
            _resolvingUrl = null;
            _useNetworkFallback = false;
          });
        }
      });
    }

    if (cachedFile == null && !_useNetworkFallback && _resolvingUrl != targetUrl) {
      _resolvingUrl = targetUrl;
      _cache.getOrFetch(targetUrl).then((file) {
        if (!mounted || _resolvingUrl != targetUrl) return;
        if (file != null) {
          _recordServiceIndex(domain, _serviceIndex);
          setState(() {
            _resolvedFile = file;
          });
        } else if (_cache.isInitialized) {
          advanceService();
        } else {
          setState(() {
            _useNetworkFallback = true;
          });
        }
      });
    }

    if (cachedFile == null && !_useNetworkFallback) {
      return SizedBox(
        width: widget.size,
        height: widget.size,
        child: defaultFallback,
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: cachedFile != null
          ? Image.file(
              cachedFile,
              key: ValueKey('${domain}_$_serviceIndex'),
              width: widget.size,
              height: widget.size,
              cacheWidth: cacheSize,
              cacheHeight: cacheSize,
              gaplessPlayback: true,
              filterQuality: FilterQuality.medium,
              fit: BoxFit.contain,
              errorBuilder: (context, error, stackTrace) {
                _cache.evictKeyForUrl(targetUrl);
                advanceService();
                return defaultFallback;
              },
            )
          : Image.network(
              targetUrl,
              key: ValueKey('${domain}_$_serviceIndex'),
              width: widget.size,
              height: widget.size,
              cacheWidth: cacheSize,
              cacheHeight: cacheSize,
              gaplessPlayback: true,
              filterQuality: FilterQuality.medium,
              fit: BoxFit.contain,
              frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                if (wasSynchronouslyLoaded || frame != null) {
                  _recordServiceIndex(domain, _serviceIndex);
                }
                return child;
              },
              errorBuilder: (context, error, stackTrace) {
                advanceService();
                return defaultFallback;
              },
            ),
    );
  }
}
