import 'package:flutter/material.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';
import '../../theme/app_theme.dart';
import '../widgets/neo_button.dart';
import 'package:save_later/config/app_constants.dart';


void showNoUrlDialog(BuildContext context) {
  final l10n = AppLocalizations.of(context)!;
  showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 300),
    pageBuilder: (context, animation, secondaryAnimation) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(context).pop(),
        child: Center(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            child: Material(
              color: Colors.transparent,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: AppDimensions.maxDialogWidth),
                child: Builder(
                  builder: (dialogContext) {
                    final colors = dialogContext.appColors;
                    return Container(
                      margin: const EdgeInsets.symmetric(horizontal: 28),
                      padding: const EdgeInsets.fromLTRB(26, 30, 26, 26),
                      decoration: BoxDecoration(
                        color: colors.card,
                        borderRadius: BorderRadius.circular(55),
                        border: Border.all(color: colors.border, width: 2.5),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Icon(Icons.error_outline, color: Color(0xFFF9A826), size: 48), // Accent/Orange color
                          const SizedBox(height: 18),
                          Text(
                            l10n.noUrl,
                            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: colors.textPrimary, height: 1.2),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            l10n.pleaseEnterLinkToSave,
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: colors.textSecondary, height: 1.35),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 24),
                          NeoButton(
                            color: AppTheme.accent,
                            shadowColor: colors.shadow,
                            borderWidth: 2.5,
                            borderRadius: 28.0,
                            shadowOffset: 3.0,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            onPressed: () => Navigator.of(context).pop(),
                            child: Text(
                              l10n.ok,
                              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: colors.onAccent, letterSpacing: 0.5),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      return ScaleTransition(
        scale: animation.drive(Tween(begin: 0.8, end: 1.0).chain(CurveTween(curve: const Cubic(0.23, 1.0, 0.32, 1.0)))),
        child: FadeTransition(opacity: animation, child: child),
      );
    },
  );
}
