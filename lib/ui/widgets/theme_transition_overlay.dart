import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

/// Wraps the application subtree and transitions between themes in a single
/// rebuild underneath a GPU-composited circular-reveal snapshot of the
/// previous frame, eliminating multi-frame `ThemeData.lerp` jank.
class ThemeTransitionScope extends StatefulWidget {
  final Widget child;

  const ThemeTransitionScope({
    super.key,
    required this.child,
  });

  static ThemeTransitionScopeState? maybeOf(BuildContext context) {
    return context.findAncestorStateOfType<ThemeTransitionScopeState>();
  }

  @override
  State<ThemeTransitionScope> createState() => ThemeTransitionScopeState();
}

class ThemeTransitionScopeState extends State<ThemeTransitionScope>
    with SingleTickerProviderStateMixin {
  static const Duration _transitionDuration = Duration(milliseconds: 480);
  static const Curve _revealCurve = Curves.easeInOutCubic;

  final GlobalKey _boundaryKey = GlobalKey();
  late final AnimationController _controller;
  late final CurvedAnimation _animation;
  late final Animation<double> _reverseFadeAnimation;

  ui.Image? _overlayImage;
  Offset? _revealOrigin;
  bool _shrinkPrevious = false;
  int _transitionEpoch = 0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: _transitionDuration,
    );
    _animation = CurvedAnimation(
      parent: _controller,
      curve: _revealCurve,
    );
    _reverseFadeAnimation = Tween<double>(begin: 1.0, end: 0.0).animate(_animation);
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        _clearOverlayImage();
      }
    });
  }

  @override
  void dispose() {
    final image = _overlayImage;
    _overlayImage = null;
    image?.dispose();
    _animation.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _disposeAfterFrame(ui.Image? image) {
    if (image == null) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      image.dispose();
    });
  }

  void _clearOverlayImage() {
    final image = _overlayImage;
    if (image == null && mounted) return;
    if (mounted) {
      setState(() {
        _overlayImage = null;
        _revealOrigin = null;
        _shrinkPrevious = false;
      });
    } else {
      _overlayImage = null;
      _revealOrigin = null;
      _shrinkPrevious = false;
    }
    _disposeAfterFrame(image);
  }

  void _startReveal({
    required ui.Image snapshot,
    required RenderRepaintBoundary boundary,
    required Offset? origin,
    required bool shrinkPrevious,
    required VoidCallback applyTheme,
  }) {
    final localOrigin =
        origin != null ? boundary.globalToLocal(origin) : null;
    final previousImage = _overlayImage;

    setState(() {
      _overlayImage = snapshot;
      _revealOrigin = localOrigin;
      _shrinkPrevious = shrinkPrevious;
    });
    _disposeAfterFrame(previousImage);

    applyTheme();
    _controller.forward(from: 0.0);
  }

  /// Captures the current rendered frame, executes [applyTheme] in a single
  /// frame underneath, and reveals it smoothly from [origin] (global coordinates).
  ///
  /// When [shrinkPrevious] is `true` (Light -> Dark), the previous snapshot
  /// collapses inward toward [origin]; when `false` (Dark -> Light), the new
  /// theme expands outward from [origin].
  void runTransition({
    Offset? origin,
    bool shrinkPrevious = false,
    required VoidCallback applyTheme,
  }) {
    final epoch = ++_transitionEpoch;
    final disableAnimations =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final boundary =
        _boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;

    if (disableAnimations || boundary == null || !boundary.hasSize) {
      applyTheme();
      return;
    }

    final dpr = MediaQuery.maybeOf(context)?.devicePixelRatio ?? 1.0;
    final pixelRatio = math.min(dpr, 2.0);

    try {
      final snapshot = boundary.toImageSync(pixelRatio: pixelRatio);
      _startReveal(
        snapshot: snapshot,
        boundary: boundary,
        origin: origin,
        shrinkPrevious: shrinkPrevious,
        applyTheme: applyTheme,
      );
      return;
    } catch (_) {
      // Boundary needs paint on this frame (e.g. switch/ink ripple); wait for
      // the frame to finish painting via async toImage before switching theme.
    }

    boundary.toImage(pixelRatio: pixelRatio).then((snapshot) {
      if (!mounted || epoch != _transitionEpoch) {
        snapshot.dispose();
        return;
      }
      _startReveal(
        snapshot: snapshot,
        boundary: boundary,
        origin: origin,
        shrinkPrevious: shrinkPrevious,
        applyTheme: applyTheme,
      );
    }).catchError((_) {
      if (mounted && epoch == _transitionEpoch) {
        applyTheme();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final overlayImage = _overlayImage;

    return RepaintBoundary(
      key: _boundaryKey,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          if (overlayImage != null)
            Positioned.fill(
              child: RepaintBoundary(
                child: IgnorePointer(
                  child: _revealOrigin == null
                      ? FadeTransition(
                          opacity: _reverseFadeAnimation,
                          child: RawImage(
                            image: overlayImage,
                            fit: BoxFit.fill,
                            filterQuality: FilterQuality.low,
                          ),
                        )
                      : AnimatedBuilder(
                          animation: _animation,
                          builder: (context, child) {
                            return ClipPath(
                              clipper: _shrinkPrevious
                                  ? _CircularShrinkClipper(
                                      center: _revealOrigin!,
                                      progress: _animation.value,
                                    )
                                  : _InvertedCircularRevealClipper(
                                      center: _revealOrigin!,
                                      progress: _animation.value,
                                    ),
                              child: child,
                            );
                          },
                          child: RawImage(
                            image: overlayImage,
                            fit: BoxFit.fill,
                            filterQuality: FilterQuality.low,
                          ),
                        ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _InvertedCircularRevealClipper extends CustomClipper<Path> {
  final Offset center;
  final double progress;

  const _InvertedCircularRevealClipper({
    required this.center,
    required this.progress,
  });

  @override
  Path getClip(Size size) {
    final dx = math.max(center.dx, size.width - center.dx);
    final dy = math.max(center.dy, size.height - center.dy);
    final maxRadius = math.sqrt((dx * dx) + (dy * dy));
    final holeRadius = maxRadius * progress;

    final path = Path()
      ..addRect(Offset.zero & size);
    if (holeRadius > 0) {
      path.addOval(Rect.fromCircle(center: center, radius: holeRadius));
    }
    return path..fillType = PathFillType.evenOdd;
  }

  @override
  bool shouldReclip(covariant _InvertedCircularRevealClipper oldClipper) {
    return oldClipper.progress != progress || oldClipper.center != center;
  }
}

class _CircularShrinkClipper extends CustomClipper<Path> {
  final Offset center;
  final double progress;

  const _CircularShrinkClipper({
    required this.center,
    required this.progress,
  });

  @override
  Path getClip(Size size) {
    final dx = math.max(center.dx, size.width - center.dx);
    final dy = math.max(center.dy, size.height - center.dy);
    final maxRadius = math.sqrt((dx * dx) + (dy * dy));
    final remainingRadius = maxRadius * (1.0 - progress).clamp(0.0, 1.0);

    final path = Path();
    if (remainingRadius > 0) {
      path.addOval(Rect.fromCircle(center: center, radius: remainingRadius));
    }
    return path;
  }

  @override
  bool shouldReclip(covariant _CircularShrinkClipper oldClipper) {
    return oldClipper.progress != progress || oldClipper.center != center;
  }
}
