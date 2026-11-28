import 'package:flutter/services.dart';

/// Centralized haptic feedback controller that respects the user's
/// in-app haptic feedback preference globally across all widgets, gestures,
/// buttons, and modals.
class AppHaptics {
  AppHaptics._();

  static bool _enabled = true;

  /// Returns whether haptic feedback is currently enabled.
  static bool get isEnabled => _enabled;

  /// Updates the global enabled state of haptic feedback.
  static void setEnabled(bool enabled) {
    _enabled = enabled;
  }

  /// Triggers a light impact haptic feedback if enabled.
  static Future<void> lightImpact() async {
    if (_enabled) {
      await HapticFeedback.lightImpact();
    }
  }

  /// Triggers a medium impact haptic feedback if enabled.
  static Future<void> mediumImpact() async {
    if (_enabled) {
      await HapticFeedback.mediumImpact();
    }
  }

  /// Triggers a heavy impact haptic feedback if enabled.
  static Future<void> heavyImpact() async {
    if (_enabled) {
      await HapticFeedback.heavyImpact();
    }
  }

  /// Triggers a selection click haptic feedback if enabled.
  static Future<void> selectionClick() async {
    if (_enabled) {
      await HapticFeedback.selectionClick();
    }
  }

  /// Triggers a standard vibration if enabled.
  static Future<void> vibrate() async {
    if (_enabled) {
      await HapticFeedback.vibrate();
    }
  }

  /// Resets the internal state, intended for unit/widget tests.
  static void resetForTesting({bool enabled = true}) {
    _enabled = enabled;
  }
}
