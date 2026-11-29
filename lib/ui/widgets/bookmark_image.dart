import 'dart:async';
import 'package:flutter/material.dart';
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

  const BookmarkImage({
    super.key,
    required this.url,
    required this.fallback,
    this.imageUrl,
  });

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
  late final AnimationController _fadeController;
  late final Animation<double> _fadeAnimation;
  bool _didStartFade = false;

  String get _cacheKey => '${widget.url}|${widget.imageUrl ?? ''}';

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
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOut,
    );
    _stage = _initialStageForWidget();
    _scheduleTimeout();
  }

  @override
  void didUpdateWidget(covariant BookmarkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url || oldWidget.imageUrl != widget.imageUrl) {
      _timeoutTimer?.cancel();
      _didStartFade = false;
      _fadeController.value = 0.0;
      _stage = _initialStageForWidget();
      _scheduleTimeout();
    }
  }

  @override
  void dispose() {
    _timeoutTimer?.cancel();
    _fadeController.dispose();
    super.dispose();
  }

  bool get _hasStoredImage =>
      widget.imageUrl != null && widget.imageUrl!.trim().isNotEmpty;

  void _scheduleTimeout() {
    _timeoutTimer?.cancel();
    if (_stage >= _dead) return;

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
        _fadeController.value = 0.0;
        if (_stage >= _dead) {
          _stage = _dead;
        } else {
          _stage++;
          _scheduleTimeout();
        }
        _recordStage(_stage);
      });
    });
  }

  String _networkUrl() {
    switch (_stage) {
      case _storedImage:
        return UrlHelper.resolveImageUrl(widget.imageUrl, widget.url) ??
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

    final dpr = MediaQuery.devicePixelRatioOf(context);

    return Stack(
      fit: StackFit.expand,
      children: [
        // Always display the fallback underneath immediately so no grey void is ever visible
        widget.fallback,
        LayoutBuilder(
          builder: (context, constraints) {
            final cacheWidth =
                constraints.hasBoundedWidth && constraints.maxWidth > 0
                    ? (constraints.maxWidth * dpr).round().clamp(160, 1200)
                    : null;

            return Image.network(
              url,
              key: ValueKey(url),
              fit: BoxFit.cover,
              cacheWidth: cacheWidth,
              gaplessPlayback: true,
              filterQuality: FilterQuality.medium,
              frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                if (wasSynchronouslyLoaded) {
                  _timeoutTimer?.cancel();
                  _recordStage(_stage);
                  return child;
                }
                if (frame != null && !_didStartFade) {
                  _didStartFade = true;
                  _timeoutTimer?.cancel();
                  _recordStage(_stage);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) {
                      _fadeController.forward(from: 0.0);
                    }
                  });
                }
                return FadeTransition(
                  opacity: _fadeAnimation,
                  child: child,
                );
              },
              errorBuilder: (_, __, ___) {
                _advanceStage();
                // Fallback is already displayed underneath in the stack
                return const SizedBox.expand();
              },
            );
          },
        ),
      ],
    );
  }
}
