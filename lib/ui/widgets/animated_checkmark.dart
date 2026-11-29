import 'package:flutter/material.dart';

/// An animated checkmark icon that smoothly scales and fades in with a snappy
/// overshoot when selected, and scales out cleanly when unselected.
class AnimatedCheckmark extends StatelessWidget {
  final bool isSelected;
  final Color color;
  final double size;

  const AnimatedCheckmark({
    super.key,
    required this.isSelected,
    this.color = const Color(0xFFFDD164),
    this.size = 18.0,
  });

  static const _ClampedOpacityAnimatable _opacityAnimatable =
      _ClampedOpacityAnimatable();

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      reverseDuration: const Duration(milliseconds: 150),
      switchInCurve: Curves.easeOutBack,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) {
        return ScaleTransition(
          scale: animation,
          child: FadeTransition(
            opacity: animation.drive(_opacityAnimatable),
            child: child,
          ),
        );
      },
      child: isSelected
          ? Icon(
              Icons.check_circle_outline,
              key: const ValueKey('animated_check_icon'),
              color: color,
              size: size,
            )
          : const SizedBox.shrink(key: ValueKey('animated_check_none')),
    );
  }
}

class _ClampedOpacityAnimatable extends Animatable<double> {
  const _ClampedOpacityAnimatable();

  @override
  double transform(double t) => t.clamp(0.0, 1.0);
}
