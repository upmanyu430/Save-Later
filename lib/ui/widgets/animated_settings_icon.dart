import 'package:flutter/material.dart';
import 'package:save_later/config/app_constants.dart';
import '../../theme/app_theme.dart';

/// A 40×40 settings row icon container that plays a crisp pop-and-bounce
/// micro-interaction whenever [triggerCount] increments, and smoothly
/// cross-fades/scales via [AnimatedSwitcher] whenever [icon] changes.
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
  static const Duration _popDuration = Duration(milliseconds: 240);

  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;
  late final Animation<double> _rotationAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: _popDuration,
    );

    _scaleAnimation = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.0, end: 0.80)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 24,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 0.80, end: 1.12)
            .chain(CurveTween(curve: Curves.easeOutBack)),
        weight: 36,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.12, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 40,
      ),
    ]).animate(_controller);

    _rotationAnimation = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 0.0, end: -0.07)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 25,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: -0.07, end: 0.06)
            .chain(CurveTween(curve: Curves.easeInOutCubic)),
        weight: 35,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 0.06, end: 0.0)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 40,
      ),
    ]).animate(_controller);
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

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: widget.bgColor ?? colors.surfaceSubtle,
        borderRadius: BorderRadius.circular(10),
      ),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          return Transform.rotate(
            angle: _rotationAnimation.value,
            child: Transform.scale(
              scale: _scaleAnimation.value,
              child: child,
            ),
          );
        },
        child: AnimatedSwitcher(
          duration: AppDurations.animationMedium,
          switchInCurve: const Cubic(0.23, 1.0, 0.32, 1.0),
          switchOutCurve: const Cubic(0.23, 1.0, 0.32, 1.0),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(scale: animation, child: child),
          ),
          child: Icon(
            widget.icon,
            key: ValueKey<IconData>(widget.icon),
            color: widget.iconColor ?? colors.textPrimary,
            size: AppDimensions.iconSizeMd,
          ),
        ),
      ),
    );
  }
}
