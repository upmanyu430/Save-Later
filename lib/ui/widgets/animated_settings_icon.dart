import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

/// A 40×40 settings row icon container that plays a smooth, continuous
/// damped-spring micro-interaction whenever [triggerCount] increments, and
/// smoothly cross-fades/scales via [AnimatedSwitcher] whenever [icon] changes.
class AnimatedSettingsIcon extends StatefulWidget {
  final IconData icon;
  final int triggerCount;
  final Color? bgColor;
  final Color? iconColor;

  const AnimatedSettingsIcon({
    super.key,
    required this.icon,
    this.triggerCount = 0,
    this.bgColor,
    this.iconColor,
  });

  @override
  State<AnimatedSettingsIcon> createState() => _AnimatedSettingsIconState();
}

class _AnimatedSettingsIconState extends State<AnimatedSettingsIcon>
    with SingleTickerProviderStateMixin {
  static const Duration _animationDuration = Duration(milliseconds: 420);
  static const Duration _iconSwitchDuration = Duration(milliseconds: 280);

  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: _animationDuration,
    );
  }

  @override
  void didUpdateWidget(covariant AnimatedSettingsIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerCount != oldWidget.triggerCount) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.value = 0.0;
      } else {
        _controller.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _computeIconScale(double t) {
    if (t <= 0.0 || t >= 1.0) return 1.0;
    final taper = 1.0 - t * t * t * t;
    final wave = math.sin(2.0 * math.pi * 1.08 * t);
    return 1.0 - 0.22 * math.exp(-2.2 * t) * wave * taper;
  }

  double _computeIconRotation(double t) {
    if (t <= 0.0 || t >= 1.0) return 0.0;
    final taper = 1.0 - t * t * t * t;
    final wave = math.sin(2.0 * math.pi * 1.08 * t);
    return -0.075 * math.exp(-2.6 * t) * wave * taper;
  }

  double _computeTileScale(double t) {
    if (t <= 0.0 || t >= 1.0) return 1.0;
    return 1.0 - 0.08 * math.exp(-3.0 * t) * math.sin(math.pi * t);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final t = _controller.value;
          final tileScale = _computeTileScale(t);
          final iconScale = _computeIconScale(t);
          final iconRotation = _computeIconRotation(t);

          return Transform.scale(
            scale: tileScale,
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: widget.bgColor ?? colors.surfaceSubtle,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Transform.rotate(
                angle: iconRotation,
                child: Transform.scale(
                  scale: iconScale,
                  child: child,
                ),
              ),
            ),
          );
        },
        child: AnimatedSwitcher(
          duration: _iconSwitchDuration,
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeOutCubic,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.65, end: 1.0).animate(animation),
              child: child,
            ),
          ),
          child: Icon(
            widget.icon,
            key: ValueKey<IconData>(widget.icon),
            color: widget.iconColor ?? colors.textPrimary,
            size: 24,
          ),
        ),
      ),
    );
  }
}
