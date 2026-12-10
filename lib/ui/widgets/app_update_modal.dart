import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';

import '../../config/app_constants.dart';
import '../../services/app_update_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/url_launcher.dart';
import 'app_modal_sheet.dart';
import 'neo_button.dart';

enum _UpdatePhase {
  checking,
  upToDate,
  available,
  downloading,
  readyToInstall,
  error,
}

/// Neo-brutalist bottom sheet that checks GitHub Releases for updates,
/// downloads the APK in-app with progress, and launches the Android installer.
class AppUpdateModal extends StatefulWidget {
  final String currentVersion;
  final AppUpdateService? updateService;

  const AppUpdateModal({
    super.key,
    required this.currentVersion,
    this.updateService,
  });

  static Future<void> show(
    BuildContext context, {
    required String currentVersion,
    AppUpdateService? updateService,
  }) {
    return showAppModalSheet<void>(
      context: context,
      builder: (_) => AppUpdateModal(
        currentVersion: currentVersion,
        updateService: updateService,
      ),
    );
  }

  @override
  State<AppUpdateModal> createState() => _AppUpdateModalState();
}

class _AppUpdateModalState extends State<AppUpdateModal> {
  late final AppUpdateService _service;
  _UpdatePhase _phase = _UpdatePhase.checking;
  AppUpdateCheckResult? _checkResult;
  File? _downloadedApk;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  bool _isCancelled = false;
  bool _needsInstallPermission = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _service = widget.updateService ?? AppUpdateService();
    _startCheck();
  }

  @override
  void dispose() {
    _isCancelled = true;
    super.dispose();
  }

  bool get _isAndroid => !kIsWeb && Platform.isAndroid;

  Future<void> _startCheck() async {
    setState(() {
      _phase = _UpdatePhase.checking;
      _errorMessage = null;
    });

    try {
      final result = await _service.checkForUpdate(
        currentVersion: widget.currentVersion,
      );
      if (!mounted) return;
      setState(() {
        _checkResult = result;
        _phase =
            result.hasUpdate ? _UpdatePhase.available : _UpdatePhase.upToDate;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.error;
        _errorMessage = AppLocalizations.of(context)!.updateCheckFailed;
      });
    }
  }

  Future<void> _startDownload() async {
    final release = _checkResult?.release;
    if (release == null) return;

    if (!_isAndroid) {
      if (release.htmlUrl.isNotEmpty) {
        await openUrl(release.htmlUrl, context: context);
      }
      return;
    }

    if (release.apkDownloadUrl == null || release.apkDownloadUrl!.isEmpty) {
      setState(() {
        _phase = _UpdatePhase.error;
        _errorMessage = AppLocalizations.of(context)!.noApkAssetFound;
      });
      return;
    }

    _isCancelled = false;
    setState(() {
      _phase = _UpdatePhase.downloading;
      _receivedBytes = 0;
      _totalBytes = release.apkSizeBytes ?? 0;
      _errorMessage = null;
    });

    try {
      final file = await _service.downloadApk(
        release: release,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _receivedBytes = received;
            if (total > 0) _totalBytes = total;
          });
        },
        isCancelled: () => _isCancelled,
      );
      if (!mounted) return;
      setState(() {
        _downloadedApk = file;
        _phase = _UpdatePhase.readyToInstall;
      });
      await _triggerInstall();
    } on AppUpdateCancelledException {
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.available;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.error;
        _errorMessage = AppLocalizations.of(context)!.updateDownloadFailed;
      });
    }
  }

  Future<void> _triggerInstall() async {
    final apk = _downloadedApk;
    if (apk == null) return;

    final allowed = await _service.canRequestPackageInstalls();
    if (!mounted) return;
    if (!allowed) {
      setState(() {
        _needsInstallPermission = true;
      });
      return;
    }

    setState(() {
      _needsInstallPermission = false;
    });

    try {
      await _service.installApk(apk);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.error;
        _errorMessage = AppLocalizations.of(context)!.updateDownloadFailed;
      });
    }
  }

  Future<void> _openInstallSettings() async {
    await _service.openInstallPermissionSettings();
  }

  void _cancelDownload() {
    _isCancelled = true;
    setState(() {
      _phase = _UpdatePhase.available;
    });
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }

  Widget _buildBadge(
    BuildContext context, {
    required IconData icon,
    required Color bgColor,
    Color? iconColor,
  }) {
    final colors = context.appColors;
    return Center(
      child: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: colors.border,
            width: 2,
          ),
        ),
        child: Icon(
          icon,
          size: 28,
          color: iconColor ?? colors.onAccent,
        ),
      ),
    );
  }

  Widget _buildPrimaryButton({
    required BuildContext context,
    required String label,
    required VoidCallback onPressed,
    Color color = AppTheme.accent,
    Color? textColor,
  }) {
    final colors = context.appColors;
    return SizedBox(
      height: AppDimensions.modalActionButtonHeight,
      child: NeoButton(
        onPressed: onPressed,
        color: color,
        shadowColor: colors.shadow,
        borderRadius: AppDimensions.radiusMd,
        borderWidth: AppDimensions.borderWidthMd,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w900,
            color: textColor ?? colors.onAccent,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.appColors;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return AppModalKeyboardLift(
      maxWidth: AppDimensions.maxModalWidth,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(55),
          border: Border.all(
            color: colors.border,
            width: 2.5,
          ),
        ),
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          AppDimensions.modalActionButtonBottomPadding + bottomInset,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 48,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: AppDimensions.paddingLg),
            ..._buildPhaseContent(context, l10n),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildPhaseContent(
    BuildContext context,
    AppLocalizations l10n,
  ) {
    final colors = context.appColors;
    switch (_phase) {
      case _UpdatePhase.checking:
        return [
          Center(
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: AppTheme.accent,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: colors.border,
                  width: 2,
                ),
              ),
              padding: const EdgeInsets.all(14),
              child: CircularProgressIndicator(
                color: colors.onAccent,
                strokeWidth: 3,
              ),
            ),
          ),
          const SizedBox(height: AppDimensions.paddingMd),
          Text(
            l10n.checkingForUpdates,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: AppDimensions.paddingSm),
          Text(
            l10n.checkForUpdatesSubtitle(widget.currentVersion),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: colors.textSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: AppDimensions.paddingLg),
          _buildPrimaryButton(
            context: context,
            label: l10n.cancel,
            color: colors.surfaceSubtle,
            textColor: colors.textPrimary,
            onPressed: () => dismissAppModalSheet(context),
          ),
        ];

      case _UpdatePhase.upToDate:
        final version =
            _checkResult?.currentVersion ?? widget.currentVersion;
        return [
          _buildBadge(
            context,
            icon: Icons.check_circle_outline_rounded,
            bgColor: AppTheme.secondary,
          ),
          const SizedBox(height: AppDimensions.paddingMd),
          Text(
            l10n.upToDateTitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: AppDimensions.paddingSm),
          Text(
            l10n.upToDateBody(version),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: colors.textSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: AppDimensions.paddingLg),
          _buildPrimaryButton(
            context: context,
            label: l10n.done,
            onPressed: () => dismissAppModalSheet(context),
          ),
        ];

      case _UpdatePhase.available:
        final result = _checkResult!;
        final release = result.release;
        final notes = release.releaseNotes.isNotEmpty
            ? release.releaseNotes
            : l10n.noReleaseNotes;
        final sizeLabel = (release.apkSizeBytes ?? 0) > 0
            ? ' • ${_formatBytes(release.apkSizeBytes!)}'
            : '';

        return [
          _buildBadge(
            context,
            icon: Icons.system_update_alt_rounded,
            bgColor: AppTheme.accent,
          ),
          const SizedBox(height: AppDimensions.paddingMd),
          Text(
            l10n.updateAvailableTitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${l10n.updateVersionTransition(result.currentVersion, release.version)}$sizeLabel',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: AppDimensions.paddingMd),
          Container(
            constraints: const BoxConstraints(maxHeight: 160),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.surfaceSubtle,
              borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
              border: Border.all(
                color: colors.border,
                width: 1.5,
              ),
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.releaseNotesLabel,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    notes,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: colors.textPrimary,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppDimensions.paddingLg),
          _buildPrimaryButton(
            context: context,
            label: _isAndroid ? l10n.downloadUpdate : l10n.openReleasePage,
            onPressed: _startDownload,
          ),
        ];

      case _UpdatePhase.downloading:
        final progress = _totalBytes > 0
            ? (_receivedBytes / _totalBytes).clamp(0.0, 1.0)
            : null;
        final percent =
            progress != null ? (progress * 100).round() : 0;

        return [
          _buildBadge(
            context,
            icon: Icons.downloading_rounded,
            bgColor: AppTheme.accent,
          ),
          const SizedBox(height: AppDimensions.paddingMd),
          Text(
            l10n.downloadingUpdate,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: AppDimensions.paddingMd),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(color: colors.border, width: 2),
                borderRadius: BorderRadius.circular(8),
              ),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 14,
                backgroundColor: colors.surfaceSubtle,
                valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.accent),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _totalBytes > 0
                    ? '${_formatBytes(_receivedBytes)} / ${_formatBytes(_totalBytes)}'
                    : _formatBytes(_receivedBytes),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: colors.textSecondary,
                ),
              ),
              if (progress != null)
                Text(
                  l10n.downloadProgressPercent(percent),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: colors.textPrimary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppDimensions.paddingLg),
          _buildPrimaryButton(
            context: context,
            label: l10n.cancel,
            color: colors.surfaceSubtle,
            textColor: colors.textPrimary,
            onPressed: _cancelDownload,
          ),
        ];

      case _UpdatePhase.readyToInstall:
        final version = _checkResult?.release.version ?? '';
        return [
          _buildBadge(
            context,
            icon: Icons.install_mobile_rounded,
            bgColor: AppTheme.secondary,
          ),
          const SizedBox(height: AppDimensions.paddingMd),
          Text(
            l10n.readyToInstallTitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: AppDimensions.paddingSm),
          Text(
            _needsInstallPermission
                ? l10n.installPermissionNeeded
                : l10n.readyToInstallBody(version),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: colors.textSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: AppDimensions.paddingLg),
          if (_needsInstallPermission) ...[
            _buildPrimaryButton(
              context: context,
              label: l10n.openInstallSettings,
              onPressed: _openInstallSettings,
            ),
            const SizedBox(height: AppDimensions.paddingSm),
            _buildPrimaryButton(
              context: context,
              label: l10n.installUpdate,
              color: colors.surfaceSubtle,
              textColor: colors.textPrimary,
              onPressed: _triggerInstall,
            ),
          ] else
            _buildPrimaryButton(
              context: context,
              label: l10n.installUpdate,
              onPressed: _triggerInstall,
            ),
        ];

      case _UpdatePhase.error:
        return [
          _buildBadge(
            context,
            icon: Icons.error_outline_rounded,
            bgColor: colors.dangerSurface,
            iconColor: colors.danger,
          ),
          const SizedBox(height: AppDimensions.paddingMd),
          Text(
            _errorMessage ?? l10n.updateCheckFailed,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: AppDimensions.paddingLg),
          _buildPrimaryButton(
            context: context,
            label: l10n.retry,
            onPressed: _startCheck,
          ),
        ];
    }
  }
}
