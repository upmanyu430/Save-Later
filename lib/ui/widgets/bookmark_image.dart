import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:save_later/config/app_constants.dart';
import '../../services/thumbnail_cache_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/url_helper.dart';

/// Displays a bookmark's preview image with graceful degradation:
///
/// 1. The stored preview `imageUrl`, resolved against the page URL.
/// 2. A page-screenshot service ([UrlHelper.fallbackPreviewUrl]) — covers
///    pages whose OpenGraph image could not be scraped (AWS WAF / Cloudflare
///    bot challenges respond 202/403 to any HTTP client) and pages whose
///    stored CDN link has expired (e.g. Instagram signed URLs).
/// 3. The static [fallback] widget.
///
/// While network images are loading, [fallback] is displayed underneath
/// with an immediate appearance, and the network image smoothly fades in
/// when decoded. A timeout ensures slow or stalled screenshot services
/// gracefully fall back to [fallback] rather than hanging.
class BookmarkImage extends StatefulWidget {
  final String? imageUrl;
  final String url;
  final Widget fallback;
  final ThumbnailCacheService? cacheService;
  final int? cacheWidth;

  const BookmarkImage({
    super.key,
    required this.url,
    required this.fallback,
    this.imageUrl,
    this.cacheService,
    this.cacheWidth,
  });

  static void recordResolvedStage(String url, String? imageUrl, int stage) {
    _BookmarkImageState.recordStageFor(url, imageUrl, stage);
  }

  /// Computes a deterministic decode width for grid cards so preloader
  /// precaching and [BookmarkImage] share the exact same [ImageCache] key.
  static int resolveGridCacheWidth(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final availableWidth = screenWidth - (AppDimensions.paddingLg * 2);
    final columnCount = (availableWidth /
            (AppDimensions.gridMaxCrossAxisExtent + AppDimensions.gridSpacingMd))
        .ceil()
        .clamp(1, 10);
    final itemWidth = (availableWidth -
            (columnCount - 1) * AppDimensions.gridSpacingMd) /
        columnCount;
    return (itemWidth * dpr).round().clamp(160, 640);
  }

  @override
  State<BookmarkImage> createState() => _BookmarkImageState();
}

class _BookmarkImageState extends State<BookmarkImage>
    with SingleTickerProviderStateMixin {
  static const int _storedImage = 0;
  static const int _screenshot = 1;
  static const int _dead = 2;
  static const int _maxStageCacheEntries = 256;

  static final Map<String, int> _stageCache = <String, int>{};

  late int _stage;
  Timer? _timeoutTimer;
  AnimationController? _fadeController;
  Animation<double>? _fadeAnimation;
  bool _didStartFade = false;
  bool _isImageFullyVisible = false;
  File? _resolvedFile;
  String? _resolvingUrl;
  bool _useNetworkFallback = false;

  void _ensureFadeController() {
    if (_fadeController != null) return;
    final controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed &&
          mounted &&
          !_isImageFullyVisible) {
        setState(() {
          _isImageFullyVisible = true;
        });
      }
    });
    _fadeController = controller;
    _fadeAnimation = CurvedAnimation(
      parent: controller,
      curve: Curves.easeOut,
    );
  }

  ThumbnailCacheService get _cache =>
      widget.cacheService ?? ThumbnailCacheService.instance;

  static String _buildCacheKey(String url, String? imageUrl) =>
      '$url|${imageUrl ?? ''}';

  String get _cacheKey => _buildCacheKey(widget.url, widget.imageUrl);

  static void recordStageFor(String url, String? imageUrl, int stage) {
    final key = _buildCacheKey(url, imageUrl);
    _stageCache.remove(key);
    _stageCache[key] = stage;
    if (_stageCache.length > _maxStageCacheEntries) {
      _stageCache.remove(_stageCache.keys.first);
    }
  }

  int _initialStageForWidget() {
    final cached = _stageCache[_cacheKey];
    if (cached != null) {
      // Refresh LRU position.
      _stageCache.remove(_cacheKey);
      _stageCache[_cacheKey] = cached;
      return cached;
    }
    return _hasStoredImage ? _storedImage : _screenshot;
  }

  void _recordStage(int stage) {
    final key = _cacheKey;
    _stageCache.remove(key);
    _stageCache[key] = stage;
    if (_stageCache.length > _maxStageCacheEntries) {
      _stageCache.remove(_stageCache.keys.first);
    }
  }

  @override
  void initState() {
    super.initState();
    _stage = _initialStageForWidget();
    _resolveCurrentStageFile();
    _scheduleTimeout();
  }

  @override
  void didUpdateWidget(covariant BookmarkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url || oldWidget.imageUrl != widget.imageUrl) {
      _timeoutTimer?.cancel();
      _didStartFade = false;
      _isImageFullyVisible = false;
      _fadeController?.value = 0.0;
      _resolvedFile = null;
      _resolvingUrl = null;
      _useNetworkFallback = false;
      _stage = _initialStageForWidget();
      _resolveCurrentStageFile();
      _scheduleTimeout();
    }
  }

  @override
  void dispose() {
    _timeoutTimer?.cancel();
    _fadeController?.dispose();
    super.dispose();
  }

  bool get _hasStoredImage {
    final raw = widget.imageUrl?.trim();
    if (raw == null || raw.isEmpty) return false;
    // Ignore previously-stored thum.io screenshots for login-walled Instagram
    // links so they don't display Instagram's sign-up modal.
    if (UrlHelper.isInstagramUrl(widget.url) &&
        raw.toLowerCase().contains('thum.io')) {
      return false;
    }
    return true;
  }

  static String? _localFilePath(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        trimmed.startsWith('//')) {
      return null;
    }
    if (lower.startsWith('file://')) {
      final uri = Uri.tryParse(trimmed);
      if (uri != null && uri.scheme == 'file') {
        try {
          return uri.toFilePath();
        } catch (_) {
          return trimmed.substring(7);
        }
      }
      return trimmed.substring(7);
    }
    if (trimmed.startsWith('/') ||
        RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(trimmed)) {
      return trimmed;
    }
    return null;
  }

  void _scheduleTimeout() {
    _timeoutTimer?.cancel();
    if (_stage >= _dead || _resolvedFile != null) return;

    final timeoutDuration = _stage == _storedImage
        ? const Duration(seconds: 8)
        : const Duration(seconds: 10);

    _timeoutTimer = Timer(timeoutDuration, () {
      if (mounted && _stage < _dead) {
        _advanceStage();
      }
    });
  }

  void _advanceStage() {
    _timeoutTimer?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _didStartFade = false;
        _isImageFullyVisible = false;
        _fadeController?.value = 0.0;
        _resolvedFile = null;
        _resolvingUrl = null;
        _useNetworkFallback = false;
        if (_stage >= _dead) {
          _stage = _dead;
        } else {
          _stage++;
          _resolveCurrentStageFile();
          _scheduleTimeout();
        }
        _recordStage(_stage);
      });
    });
  }

  void _resolveCurrentStageFile() {
    if (_stage >= _dead) return;
    if (_stage == _storedImage) {
      final localPath = _localFilePath(widget.imageUrl);
      if (localPath != null) {
        final file = File(localPath);
        if (file.existsSync()) {
          _resolvedFile = file;
          _resolvingUrl = localPath;
          _timeoutTimer?.cancel();
        } else {
          _advanceStage();
        }
        return;
      }
    }
    final url = _networkUrl();
    if (url.trim().isEmpty) {
      _advanceStage();
      return;
    }

    final syncFile = _cache.getCachedFileSync(url);
    if (syncFile != null) {
      _resolvedFile = syncFile;
      _resolvingUrl = url;
      _timeoutTimer?.cancel();
      return;
    }

    if (_resolvingUrl == url) return;
    _resolvingUrl = url;
    _cache.getOrFetch(url).then((file) {
      if (!mounted || _resolvingUrl != url) return;
      if (file != null) {
        _timeoutTimer?.cancel();
        setState(() {
          _resolvedFile = file;
        });
      } else if (_cache.isInitialized) {
        _advanceStage();
      } else {
        setState(() {
          _useNetworkFallback = true;
        });
      }
    });
  }

  String _networkUrl() {
    switch (_stage) {
      case _storedImage:
        return _localFilePath(widget.imageUrl) ??
            UrlHelper.resolveImageUrl(widget.imageUrl, widget.url) ??
            widget.imageUrl!;
      case _screenshot:
        return UrlHelper.fallbackPreviewUrl(widget.url);
      default:
        return ''; // unreachable
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_stage >= _dead) {
      return widget.fallback;
    }

    final url = _networkUrl();
    if (url.trim().isEmpty) {
      return widget.fallback;
    }

    final localPath =
        _stage == _storedImage ? _localFilePath(widget.imageUrl) : null;
    final fileToRender = _resolvedFile ??
        (localPath != null ? File(localPath) : _cache.getCachedFileSync(url));

    Widget buildImageFrame(
      BuildContext context,
      Widget child,
      int? frame,
      bool wasSynchronouslyLoaded,
    ) {
      if (wasSynchronouslyLoaded) {
        _timeoutTimer?.cancel();
        _recordStage(_stage);
        if (!_isImageFullyVisible) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && !_isImageFullyVisible) {
              setState(() {
                _isImageFullyVisible = true;
              });
            }
          });
        }
        return child;
      }
      if (frame != null && !_didStartFade) {
        _didStartFade = true;
        _timeoutTimer?.cancel();
        _recordStage(_stage);
        _ensureFadeController();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _fadeController?.forward(from: 0.0);
          }
        });
      }
      final fade = _fadeAnimation;
      if (fade == null) {
        return const SizedBox.expand();
      }
      return FadeTransition(
        opacity: fade,
        child: child,
      );
    }

    Widget buildSizedImage(int? cacheWidth) {
      if (fileToRender != null) {
        return Image.file(
          fileToRender,
          key: ValueKey(fileToRender.path),
          fit: BoxFit.cover,
          cacheWidth: cacheWidth,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          frameBuilder: buildImageFrame,
          errorBuilder: (_, __, ___) {
            if (localPath == null) {
              _cache.evictKeyForUrl(url);
            }
            _advanceStage();
            return const SizedBox.expand();
          },
        );
      }

      return Image.network(
        url,
        key: ValueKey(url),
        fit: BoxFit.cover,
        cacheWidth: cacheWidth,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        frameBuilder: buildImageFrame,
        errorBuilder: (_, __, ___) {
          _advanceStage();
          return const SizedBox.expand();
        },
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: context.appColors.surfaceSubtle),
        // Show fallback while loading, then fade it out so transparent PNGs
        // never let placeholder icons bleed through.
        if (!_isImageFullyVisible)
          _fadeAnimation != null
              ? FadeTransition(
                  opacity: ReverseAnimation(_fadeAnimation!),
                  child: widget.fallback,
                )
              : widget.fallback,
        if (fileToRender != null || _useNetworkFallback)
          if (widget.cacheWidth != null)
            buildSizedImage(widget.cacheWidth)
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final dpr = MediaQuery.devicePixelRatioOf(context);
                final cacheWidth =
                    constraints.hasBoundedWidth && constraints.maxWidth > 0
                        ? (constraints.maxWidth * dpr).round().clamp(160, 640)
                        : null;
                return buildSizedImage(cacheWidth);
              },
            ),
      ],
    );
  }
}
