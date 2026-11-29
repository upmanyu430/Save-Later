import 'package:flutter/material.dart';
import 'app_success_dialog.dart';

/// Backward-compatible alias for [AppSuccessDialog] specifically for move-to-collection operations.
class MovedSuccessDialog extends StatelessWidget {
  final String title;
  final String message;
  final String buttonText;
  final VoidCallback? onConfirm;

  const MovedSuccessDialog({
    super.key,
    this.title = 'Moved successfully',
    this.message = 'The link has been moved to the selected collection.',
    this.buttonText = 'OK',
    this.onConfirm,
  });

  static Future<void> show({
    required BuildContext context,
    String title = 'Moved successfully',
    String message = 'The link has been moved to the selected collection.',
    String buttonText = 'OK',
    VoidCallback? onConfirm,
  }) {
    return AppSuccessDialog.show(
      context: context,
      title: title,
      message: message,
      buttonText: buttonText,
      onConfirm: onConfirm,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppSuccessDialog(
      title: title,
      message: message,
      buttonText: buttonText,
      onConfirm: onConfirm,
    );
  }
}
