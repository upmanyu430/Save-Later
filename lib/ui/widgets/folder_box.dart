import 'package:flutter/material.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';
import '../../models/collection.dart';
import '../../theme/app_theme.dart';
import 'package:save_later/config/app_constants.dart';
import 'neo_pressable.dart';

class FolderBox extends StatelessWidget {
  final String title;
  final String itemCountText;
  final Color folderColor;
  final VoidCallback onTap;
  final bool hasNewItems;
  final int newCount;
  final IconData icon;
  final bool forceBold;
  final bool showTab;
  final GlobalKey? bodyKey;
  final GestureLongPressStartCallback? onLongPressStart;
  final GestureLongPressMoveUpdateCallback? onLongPressMoveUpdate;
  final GestureLongPressEndCallback? onLongPressEnd;
  final VoidCallback? onLongPressCancel;
  final double shadowOffset;
  final bool isInteractive;
  final bool enableFeedback;

  const FolderBox({
    super.key,
    required this.title,
    required this.itemCountText,
    required this.folderColor,
    required this.onTap,
    this.hasNewItems = false,
    this.newCount = 0,
    this.icon = Icons.folder_outlined,
    this.forceBold = false,
    this.showTab = true,
    this.bodyKey,
    this.onLongPressStart,
    this.onLongPressMoveUpdate,
    this.onLongPressEnd,
    this.onLongPressCancel,
    this.shadowOffset = 2.5,
    this.isInteractive = true,
    this.enableFeedback = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final showBadge = hasNewItems || newCount > 0;
    final badgeText = newCount > 0
        ? '$newCount ${AppLocalizations.of(context)!.newBadge}'
        : AppLocalizations.of(context)!.newBadge;

    final bodyContent = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            // Inner colored square with icon
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: folderColor,
                borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
                border: Border.all(
                  color: colors.border,
                  width: 2.0,
                ),
              ),
              child: Center(
                child: Icon(
                  icon,
                  color: BookmarkCollection.isWhiteIconColor(folderColor)
                      ? Colors.white
                      : colors.onAccent,
                  size: AppDimensions.iconSizeLg,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showBadge) ...[
                    Align(
                      alignment: Alignment.centerRight,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFD166),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: colors.onAccent,
                            width: 1.5,
                          ),
                        ),
                        child: Text(
                          badgeText,
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight:
                                forceBold ? FontWeight.bold : FontWeight.w900,
                            color: colors.onAccent,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                  ],
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      itemCountText,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const Spacer(),
        Text(
          title,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: colors.textPrimary,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );

    Widget buildPressable(double? tabWidth) {
      final body = Container(
        key: bodyKey,
        padding: const EdgeInsets.all(AppDimensions.paddingLg),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(AppDimensions.radiusLg),
          border: Border.all(
            color: colors.border,
            width: AppDimensions.borderWidthMd,
          ),
        ),
        child: bodyContent,
      );

      const tabHeight = 32.0;

      final Widget foreground = tabWidth == null
          ? body
          : Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  child: Container(
                    width: tabWidth,
                    height: tabHeight,
                    decoration: BoxDecoration(
                      color: folderColor,
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(AppDimensions.radiusLg),
                        topRight: Radius.circular(AppDimensions.radiusLg),
                      ),
                      border: Border.all(
                        color: colors.border,
                        width: AppDimensions.borderWidthMd,
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 15.0),
                  child: body,
                ),
              ],
            );

      final pressable = NeoPressable(
        onTap: isInteractive ? onTap : null,
        onLongPressStart: isInteractive ? onLongPressStart : null,
        onLongPressMoveUpdate: isInteractive ? onLongPressMoveUpdate : null,
        onLongPressEnd: isInteractive ? onLongPressEnd : null,
        onLongPressCancel: isInteractive ? onLongPressCancel : null,
        shadowOffset: shadowOffset,
        scaleSquash: 0.025,
        enableFeedback: enableFeedback,
        child: foreground,
        childBuilder: (context, t, currentShadow, child) => child!,
      );

      if (shadowOffset <= 0) return pressable;

      return Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          if (tabWidth != null)
            Positioned(
              top: shadowOffset,
              left: shadowOffset,
              child: IgnorePointer(
                child: Container(
                  width: tabWidth,
                  height: tabHeight,
                  decoration: BoxDecoration(
                    color: colors.shadow,
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(AppDimensions.radiusLg),
                      topRight: Radius.circular(AppDimensions.radiusLg),
                    ),
                  ),
                ),
              ),
            ),
          Positioned.fill(
            top: tabWidth != null ? 15.0 : 0.0,
            child: IgnorePointer(
              child: Transform.translate(
                offset: Offset(shadowOffset, shadowOffset),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.shadow,
                    borderRadius: BorderRadius.circular(AppDimensions.radiusLg),
                  ),
                ),
              ),
            ),
          ),
          pressable,
        ],
      );
    }

    if (!showTab) {
      return buildPressable(null);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final cardWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : (MediaQuery.sizeOf(context).width * 0.45);
        final tabWidth = (cardWidth * 0.46).clamp(68.0, 100.0);
        return buildPressable(tabWidth);
      },
    );
  }
}
