import 'package:flutter/material.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:save_later/config/app_constants.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../config/app_config.dart';
import '../../providers/app_settings_provider.dart';
import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../utils/app_haptics.dart';
import '../../utils/url_launcher.dart';
import '../widgets/animated_settings_icon.dart';
import '../widgets/app_update_modal.dart';
import '../widgets/backup_restore_modal.dart';
import '../widgets/coming_soon_modal.dart';
import '../widgets/delete_confirmation_dialog.dart';
import '../widgets/home_headline_modal.dart';
import '../widgets/language_picker_modal.dart';
import '../widgets/neo_box.dart';
import '../widgets/neo_button.dart';
import '../widgets/neo_switch.dart';
import '../widgets/theme_transition_overlay.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final GlobalKey _darkModeIconKey = GlobalKey();
  final GlobalKey _darkModeSwitchKey = GlobalKey();
  final Map<String, int> _iconTriggers = <String, int>{};
  String _appVersion = '1.0.0';
  String _buildNumber = '1';

  void _pulseIcon(String id) {
    if (!mounted) return;
    setState(() {
      _iconTriggers[id] = (_iconTriggers[id] ?? 0) + 1;
    });
  }

  @override
  void initState() {
    super.initState();
    _loadPackageInfo();
    ref.read(appSettingsProvider.notifier).ensureLoaded();
  }

  Future<void> _loadPackageInfo() async {
    final packageInfo = await PackageInfo.fromPlatform();
    if (!mounted) return;
    setState(() {
      _appVersion =
          packageInfo.version.isNotEmpty ? packageInfo.version : '1.0.0';
      _buildNumber =
          packageInfo.buildNumber.isNotEmpty ? packageInfo.buildNumber : '1';
    });
  }

  void _triggerHapticIfEnabled() {
    if (ref.read(appSettingsProvider).hapticFeedback) {
      AppHaptics.lightImpact();
    }
  }

  void _toggleDarkMode(bool nextValue) {
    _pulseIcon('darkMode');
    Offset? origin;
    final iconBox =
        _darkModeIconKey.currentContext?.findRenderObject() as RenderBox?;
    final switchBox =
        _darkModeSwitchKey.currentContext?.findRenderObject() as RenderBox?;
    final targetBox =
        (iconBox != null && iconBox.hasSize) ? iconBox : switchBox;
    if (targetBox != null && targetBox.hasSize) {
      origin = targetBox.localToGlobal(
        targetBox.size.center(Offset.zero),
      );
    }

    void apply() => ref.read(appSettingsProvider.notifier).setDarkMode(nextValue);

    final scope = ThemeTransitionScope.maybeOf(context);
    if (scope != null) {
      scope.runTransition(
        origin: origin,
        shrinkPrevious: nextValue,
        applyTheme: apply,
      );
    } else {
      apply();
    }
  }

  Future<void> _openUrl(String url) async {
    _triggerHapticIfEnabled();
    await openUrl(url, context: context);
  }

  Future<void> _sendFeedback() async {
    _triggerHapticIfEnabled();
    final Uri emailLaunchUri = Uri(
      scheme: 'mailto',
      path: AppConfig.supportEmail,
      query: 'subject=${AppConfig.appName} Feedback',
    );
    try {
      await launchUrl(emailLaunchUri);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.couldNotOpenEmailClient),
          ),
        );
      }
    }
  }

  Future<void> _deleteData(BuildContext ctx) async {
    _triggerHapticIfEnabled();
    final l10n = AppLocalizations.of(ctx)!;
    final confirm = await DeleteConfirmationDialog.show(
      context: ctx,
      title: l10n.deleteAllDataTitle,
      message: l10n.deleteAllDataConfirmation,
      confirmText: l10n.delete,
      cancelText: l10n.cancel,
    );

    if (confirm == true && mounted) {
      final repo = ref.read(repositoryProvider);
      final isar = await repo.db;
      await isar.writeTxn(() async {
        await isar.clear();
      });

      if (!mounted) return;
      ref.invalidate(collectionsProvider);
      ref.invalidate(allCollectionsProvider);
      ref.invalidate(singleCollectionProvider);
      ref.invalidate(subCollectionsProvider);
      ref.invalidate(bookmarksProvider);
      ref.invalidate(unsortedBookmarksProvider);
      ref.invalidate(collectionBookmarksProvider);
      ref.invalidate(allTagsProvider);
      ref.invalidate(savingBookmarkIdsProvider);
      ref.invalidate(refreshingBookmarkIdsProvider);

      if (ctx.mounted) {
        ScaffoldMessenger.of(ctx).showSnackBar(
          SnackBar(content: Text(l10n.allDataDeleted)),
        );
      }
    }
  }

  Widget _buildSectionHeader(BuildContext context, String title) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 8, left: 4),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w800,
          color: colors.textSecondary,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Widget _buildGroupedSection(BuildContext context, List<Widget> rows) {
    final colors = context.appColors;
    final children = <Widget>[];
    for (var i = 0; i < rows.length; i++) {
      children.add(rows[i]);
      if (i < rows.length - 1) {
        children.add(
          Divider(
            height: 1,
            thickness: 1,
            color: colors.divider,
          ),
        );
      }
    }

    return RepaintBoundary(
      child: NeoBox(
        padding: EdgeInsets.zero,
        borderRadius: AppDimensions.radiusXxl,
        borderWidth: AppDimensions.borderWidthMd,
        color: colors.card,
        borderColor: colors.border,
        shadowColor: colors.shadow,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(
            AppDimensions.radiusXxl - AppDimensions.borderWidthMd,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: children,
          ),
        ),
      ),
    );
  }

  Widget _buildSettingRow({
    required BuildContext context,
    required String title,
    String? subtitle,
    required Widget icon,
    required Widget trailing,
    VoidCallback? onTap,
    Color? titleColor,
  }) {
    final colors = context.appColors;
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            icon,
            const SizedBox(width: AppDimensions.paddingLg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: titleColor ?? colors.textPrimary,
                    ),
                  ),
                  if (subtitle != null && subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: AppDimensions.paddingSm),
            trailing,
          ],
        ),
      ),
    );

    if (onTap == null) {
      return content;
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        enableFeedback: AppHaptics.isEnabled,
        child: content,
      ),
    );
  }

  Widget _buildIconContainer(
    BuildContext context,
    IconData icon, {
    required String id,
    Color? bgColor,
    Color? iconColor,
  }) {
    return AnimatedSettingsIcon(
      icon: icon,
      triggerCount: _iconTriggers[id] ?? 0,
      bgColor: bgColor,
      iconColor: iconColor,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.appColors;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // Top Bar
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.paddingLg,
                vertical: AppDimensions.paddingLg,
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: NeoButton(
                        onPressed: () {
                          if (Navigator.of(context).canPop()) {
                            context.pop();
                          }
                        },
                        padding: EdgeInsets.zero,
                        color: colors.card,
                        borderRadius: AppDimensions.radiusMd,
                        borderWidth: AppDimensions.borderWidthMd,
                        child: Icon(
                          Icons.arrow_back,
                          size: AppDimensions.iconSizeMd,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                  Text(
                    l10n.settings,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: colors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),

            // Content
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  AppDimensions.paddingLg,
                  AppDimensions.paddingSm,
                  AppDimensions.paddingLg,
                  AppDimensions.paddingSm + bottomInset,
                ),
                children: [
                  _buildSectionHeader(context, l10n.preferences),
                  _buildGroupedSection(
                    context,
                    [
                      Consumer(
                        builder: (context, rowRef, _) {
                          final enabled = rowRef.watch(
                            appSettingsProvider.select((s) => s.hapticFeedback),
                          );
                          final notifier =
                              rowRef.read(appSettingsProvider.notifier);
                          return _buildSettingRow(
                            context: context,
                            title: l10n.hapticFeedback,
                            subtitle: l10n.hapticFeedbackSubtitle,
                            icon: _buildIconContainer(
                              context,
                              Icons.bolt,
                              id: 'hapticFeedback',
                            ),
                            onTap: () {
                              _pulseIcon('hapticFeedback');
                              notifier.setHapticFeedback(!enabled);
                            },
                            trailing: NeoSwitch(
                              value: enabled,
                              onChanged: (value) {
                                _pulseIcon('hapticFeedback');
                                notifier.setHapticFeedback(value);
                              },
                              semanticLabel: l10n.hapticFeedback,
                            ),
                          );
                        },
                      ),
                      Consumer(
                        builder: (context, rowRef, _) {
                          final enabled = rowRef.watch(
                            appSettingsProvider.select((s) => s.darkMode),
                          );
                          return _buildSettingRow(
                            context: context,
                            title: l10n.darkMode,
                            subtitle: l10n.darkModeSubtitle,
                            icon: KeyedSubtree(
                              key: _darkModeIconKey,
                              child: _buildIconContainer(
                                context,
                                enabled
                                    ? Icons.nightlight_outlined
                                    : Icons.wb_sunny_outlined,
                                id: 'darkMode',
                              ),
                            ),
                            onTap: () => _toggleDarkMode(!enabled),
                            trailing: NeoSwitch(
                              key: _darkModeSwitchKey,
                              value: enabled,
                              onChanged: _toggleDarkMode,
                              semanticLabel: l10n.darkMode,
                            ),
                          );
                        },
                      ),
                      Consumer(
                        builder: (context, rowRef, _) {
                          final languageCode = rowRef.watch(
                            appSettingsProvider.select((s) => s.languageCode),
                          );
                          return _buildSettingRow(
                            context: context,
                            title: l10n.language,
                            subtitle: languageDisplayName(languageCode),
                            icon: _buildIconContainer(
                              context,
                              Icons.language,
                              id: 'language',
                            ),
                            onTap: () {
                              _pulseIcon('language');
                              _triggerHapticIfEnabled();
                              LanguagePickerModal.show(context);
                            },
                            trailing: Icon(
                              Icons.open_in_new,
                              color: colors.textSecondary,
                              size: 20,
                            ),
                          );
                        },
                      ),
                      Consumer(
                        builder: (context, rowRef, _) {
                          final customHeadline = rowRef.watch(
                            appSettingsProvider
                                .select((s) => s.customHomeHeadline),
                          );
                          final currentHeadline =
                              customHeadline ?? l10n.saveNowFindAnytime;
                          final headlinePreview = currentHeadline.replaceAll(
                            RegExp(r'\s*\n\s*'),
                            ' ',
                          );
                          return _buildSettingRow(
                            context: context,
                            title: l10n.homeHeadline,
                            subtitle: headlinePreview,
                            icon: _buildIconContainer(
                              context,
                              Icons.home_outlined,
                              id: 'homeHeadline',
                            ),
                            onTap: () {
                              _pulseIcon('homeHeadline');
                              _triggerHapticIfEnabled();
                              HomeHeadlineModal.show(
                                context,
                                currentHeadline: currentHeadline,
                              );
                            },
                            trailing: Icon(
                              Icons.chevron_right,
                              color: colors.textSecondary,
                            ),
                          );
                        },
                      ),
                      Consumer(
                        builder: (context, rowRef, _) {
                          final enabled = rowRef.watch(
                            appSettingsProvider
                                .select((s) => s.newSaveReminders),
                          );
                          final notifier =
                              rowRef.read(appSettingsProvider.notifier);
                          return _buildSettingRow(
                            context: context,
                            title: l10n.newSaveReminders,
                            subtitle: l10n.newSaveRemindersSubtitle,
                            icon: _buildIconContainer(
                              context,
                              Icons.notifications_none,
                              id: 'newSaveReminders',
                            ),
                            onTap: () {
                              _pulseIcon('newSaveReminders');
                              notifier.setNewSaveReminders(!enabled);
                            },
                            trailing: NeoSwitch(
                              value: enabled,
                              onChanged: (value) {
                                _pulseIcon('newSaveReminders');
                                notifier.setNewSaveReminders(value);
                              },
                              semanticLabel: l10n.newSaveReminders,
                            ),
                          );
                        },
                      ),
                    ],
                  ),

                  _buildSectionHeader(context, l10n.dataAndStorage),
                  _buildGroupedSection(
                    context,
                    [
                      _buildSettingRow(
                        context: context,
                        title: l10n.cloudSync,
                        subtitle: l10n.cloudSyncSubtitle,
                        icon: _buildIconContainer(
                          context,
                          Icons.cloud_outlined,
                          id: 'cloudSync',
                        ),
                        onTap: () {
                          _pulseIcon('cloudSync');
                          _triggerHapticIfEnabled();
                          ComingSoonModal.show(
                            context,
                            icon: Icons.cloud_outlined,
                            iconBackgroundColor: AppTheme.secondary,
                            title: l10n.cloudSyncComingSoonTitle,
                            body: l10n.cloudSyncComingSoonBody,
                          );
                        },
                        trailing: Icon(
                          Icons.chevron_right,
                          color: colors.textSecondary,
                        ),
                      ),
                      _buildSettingRow(
                        context: context,
                        title: l10n.backupAndRestore,
                        subtitle: l10n.backupAndRestoreSubtitle,
                        icon: _buildIconContainer(
                          context,
                          Icons.inventory_2_outlined,
                          id: 'backupAndRestore',
                        ),
                        onTap: () {
                          _pulseIcon('backupAndRestore');
                          _triggerHapticIfEnabled();
                          BackupRestoreModal.show(context);
                        },
                        trailing: Icon(
                          Icons.chevron_right,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),

                  _buildSectionHeader(context, l10n.support),
                  _buildGroupedSection(
                    context,
                    [
                      _buildSettingRow(
                        context: context,
                        title: l10n.howTo,
                        subtitle: l10n.howToSubtitle(AppConfig.appName),
                        icon: _buildIconContainer(
                          context,
                          Icons.book_outlined,
                          id: 'howTo',
                        ),
                        onTap: () {
                          _pulseIcon('howTo');
                          _openUrl(AppConfig.howToUrl);
                        },
                        trailing: Icon(
                          Icons.chevron_right,
                          color: colors.textSecondary,
                        ),
                      ),
                      _buildSettingRow(
                        context: context,
                        title: l10n.sendFeedback,
                        subtitle: l10n.sendFeedbackSubtitle(AppConfig.appName),
                        icon: _buildIconContainer(
                          context,
                          Icons.chat_bubble_outline,
                          id: 'sendFeedback',
                        ),
                        onTap: () {
                          _pulseIcon('sendFeedback');
                          _sendFeedback();
                        },
                        trailing: Icon(
                          Icons.open_in_new,
                          color: colors.textSecondary,
                          size: 20,
                        ),
                      ),
                      _buildSettingRow(
                        context: context,
                        title: l10n.privacyPolicy,
                        subtitle: null,
                        icon: _buildIconContainer(
                          context,
                          Icons.lock_outline,
                          id: 'privacyPolicy',
                        ),
                        onTap: () {
                          _pulseIcon('privacyPolicy');
                          _openUrl(AppConfig.privacyPolicyUrl);
                        },
                        trailing: Icon(
                          Icons.open_in_new,
                          color: colors.textSecondary,
                          size: 20,
                        ),
                      ),
                      _buildSettingRow(
                        context: context,
                        title: l10n.termsOfService,
                        subtitle: null,
                        icon: _buildIconContainer(
                          context,
                          Icons.description_outlined,
                          id: 'termsOfService',
                        ),
                        onTap: () {
                          _pulseIcon('termsOfService');
                          _openUrl(AppConfig.termsOfServiceUrl);
                        },
                        trailing: Icon(
                          Icons.open_in_new,
                          color: colors.textSecondary,
                          size: 20,
                        ),
                      ),
                    ],
                  ),

                  _buildSectionHeader(context, l10n.account),
                  _buildGroupedSection(
                    context,
                    [
                      _buildSettingRow(
                        context: context,
                        title: l10n.deleteAllData,
                        subtitle: l10n.deleteAllDataSubtitle,
                        titleColor: colors.danger,
                        icon: _buildIconContainer(
                          context,
                          Icons.delete_outline,
                          id: 'deleteAllData',
                          bgColor: colors.dangerSurface,
                          iconColor: colors.danger,
                        ),
                        onTap: () {
                          _pulseIcon('deleteAllData');
                          _deleteData(context);
                        },
                        trailing: const SizedBox.shrink(),
                      ),
                    ],
                  ),

                  _buildSectionHeader(context, l10n.updates),
                  _buildGroupedSection(
                    context,
                    [
                      _buildSettingRow(
                        context: context,
                        title: l10n.checkForUpdates,
                        subtitle: l10n.checkForUpdatesSubtitle(_appVersion),
                        icon: _buildIconContainer(
                          context,
                          Icons.system_update_alt_rounded,
                          id: 'checkForUpdates',
                        ),
                        onTap: () {
                          _pulseIcon('checkForUpdates');
                          _triggerHapticIfEnabled();
                          AppUpdateModal.show(
                            context,
                            currentVersion: _appVersion,
                          );
                        },
                        trailing: Icon(
                          Icons.chevron_right,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: AppDimensions.paddingXl),
                  Center(
                    child: Text(
                      l10n.versionWithBuildLabel(_appVersion, _buildNumber),
                      style: TextStyle(
                        color: colors.textMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppDimensions.paddingXl),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
