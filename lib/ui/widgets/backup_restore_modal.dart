import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../config/app_constants.dart';
import '../../providers/app_settings_provider.dart';
import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../utils/app_haptics.dart';
import '../../utils/bookmark_backup_service.dart';
import '../../utils/netscape_bookmark_service.dart';
import 'app_modal_sheet.dart';
import 'neo_box.dart';
import 'neo_button.dart';

class PickedBackupFile {
  final String name;
  final Uint8List bytes;

  const PickedBackupFile({
    required this.name,
    required this.bytes,
  });
}

typedef BackupFilePicker = Future<PickedBackupFile?> Function(
  List<String> allowedExtensions,
);

typedef BackupExportHandler = Future<void> Function(
  String fileName,
  Uint8List bytes,
  String mimeType,
  String subject,
);

class BackupRestoreModal extends ConsumerStatefulWidget {
  final BackupFilePicker? pickFile;
  final BackupExportHandler? exportFile;

  const BackupRestoreModal({
    super.key,
    this.pickFile,
    this.exportFile,
  });

  static Future<void> show(
    BuildContext context, {
    BackupFilePicker? pickFile,
    BackupExportHandler? exportFile,
  }) {
    return showAppModalSheet<void>(
      context: context,
      builder: (_) => BackupRestoreModal(
        pickFile: pickFile,
        exportFile: exportFile,
      ),
    );
  }

  @override
  ConsumerState<BackupRestoreModal> createState() => _BackupRestoreModalState();
}

class _BackupRestoreModalState extends ConsumerState<BackupRestoreModal> {
  bool _isBusy = false;
  bool _showExportFormats = false;
  String? _statusMessage;

  Future<PickedBackupFile?> _pickFileWithExtensions(
    List<String> allowedExtensions,
  ) async {
    if (widget.pickFile != null) {
      return widget.pickFile!(allowedExtensions);
    }

    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: allowedExtensions,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) return null;

    final file = picked.files.first;
    final Uint8List bytes;
    if (file.bytes != null) {
      bytes = file.bytes!;
    } else if (file.path != null) {
      bytes = await File(file.path!).readAsBytes();
    } else {
      throw Exception('Empty file');
    }

    return PickedBackupFile(name: file.name, bytes: bytes);
  }

  Future<void> _writeAndShareExportedFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    required String subject,
  }) async {
    if (widget.exportFile != null) {
      await widget.exportFile!(fileName, bytes, mimeType, subject);
      return;
    }
    final tempDir = await getTemporaryDirectory();
    final outFile = File('${tempDir.path}/$fileName');
    await outFile.writeAsBytes(bytes);
    await Share.shareXFiles(
      [XFile(outFile.path, mimeType: mimeType)],
      subject: subject,
    );
  }

  void _invalidateLibraryProviders() {
    ref.invalidate(collectionsProvider);
    ref.invalidate(allCollectionsProvider);
    ref.invalidate(singleCollectionProvider);
    ref.invalidate(subCollectionsProvider);
    ref.invalidate(bookmarksProvider);
    ref.invalidate(unsortedBookmarksProvider);
    ref.invalidate(collectionBookmarksProvider);
    ref.invalidate(allTagsProvider);
  }

  Future<void> _exportInFormat(BookmarkExportFormat format) async {
    if (_isBusy) return;
    final l10n = AppLocalizations.of(context)!;
    final settings = ref.read(appSettingsProvider);
    if (settings.hapticFeedback) AppHaptics.lightImpact();

    setState(() {
      _isBusy = true;
      _statusMessage = l10n.exportingBookmarks;
    });

    try {
      final repo = ref.read(repositoryProvider);
      final collections = await repo.getAllCollections();
      final bookmarks = await repo.getBookmarks();

      final now = DateTime.now();
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';

      final String fileName;
      final String mimeType;
      final String subject;
      final Uint8List bytes;

      switch (format) {
        case BookmarkExportFormat.zip:
          fileName = 'save_later_backup_$stamp.zip';
          mimeType = 'application/zip';
          subject = 'Save Later Full Backup';
          bytes = BookmarkBackupService.generateBackupZipBytes(
            collections: collections,
            bookmarks: bookmarks,
            settings: settings,
            exportedAt: now,
          );

        case BookmarkExportFormat.json:
          fileName = 'save_later_backup_$stamp.json';
          mimeType = 'application/json';
          subject = 'Save Later JSON Backup';
          final jsonText = BookmarkBackupService.generateBackupJson(
            collections: collections,
            bookmarks: bookmarks,
            settings: settings,
            exportedAt: now,
          );
          bytes = Uint8List.fromList(utf8.encode(jsonText));

        case BookmarkExportFormat.html:
          fileName = 'save_later_bookmarks_$stamp.html';
          mimeType = 'text/html';
          subject = 'Save Later Bookmarks Backup';
          final html = NetscapeBookmarkService.generateNetscapeHtml(
            collections: collections,
            bookmarks: bookmarks,
          );
          bytes = Uint8List.fromList(utf8.encode(html));

        case BookmarkExportFormat.csv:
          fileName = 'save_later_bookmarks_$stamp.csv';
          mimeType = 'text/csv';
          subject = 'Save Later Bookmarks CSV';
          final csv = BookmarkBackupService.generateBookmarksCsv(
            collections: collections,
            bookmarks: bookmarks,
          );
          bytes = Uint8List.fromList(utf8.encode(csv));
      }

      await _writeAndShareExportedFile(
        fileName: fileName,
        bytes: bytes,
        mimeType: mimeType,
        subject: subject,
      );

      if (!mounted) return;
      dismissAppModalSheet(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.exportSuccess)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _statusMessage = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.backupError(e.toString()))),
      );
    }
  }

  Future<void> _importBookmarks() async {
    if (_isBusy) return;
    final l10n = AppLocalizations.of(context)!;
    final haptics = ref.read(appSettingsProvider).hapticFeedback;
    if (haptics) AppHaptics.lightImpact();

    try {
      final picked = await _pickFileWithExtensions(
        const ['csv', 'html', 'htm', 'json'],
      );
      if (picked == null) return;

      setState(() {
        _isBusy = true;
        _statusMessage = l10n.importingBookmarks;
      });

      final repo = ref.read(repositoryProvider);
      final result = await BookmarkBackupService.importBookmarksFromBytes(
        bytes: picked.bytes,
        fileName: picked.name,
        repository: repo,
      );

      _invalidateLibraryProviders();

      if (!mounted) return;
      dismissAppModalSheet(context);
      final message = (result.importedCount == 0 && result.skippedCount == 0)
          ? l10n.importNoBookmarksFound
          : l10n.importSuccess(result.importedCount, result.skippedCount);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _statusMessage = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.backupError(e.toString()))),
      );
    }
  }

  Future<void> _restoreFromBackup() async {
    if (_isBusy) return;
    final l10n = AppLocalizations.of(context)!;
    final haptics = ref.read(appSettingsProvider).hapticFeedback;
    if (haptics) AppHaptics.lightImpact();

    try {
      final picked = await _pickFileWithExtensions(const ['zip', 'json']);
      if (picked == null) return;

      // Validate and parse completely before prompting or touching Isar.
      final ParsedBackupPackage package;
      try {
        package = BookmarkBackupService.parseBackupBytes(
          bytes: picked.bytes,
          fileName: picked.name,
        );
      } on FormatException {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.invalidBackupFile)),
        );
        return;
      }

      if (!mounted) return;
      final selectedMode = await _promptRestoreMode(package);
      if (selectedMode == null || !mounted) return;

      setState(() {
        _isBusy = true;
        _statusMessage = l10n.restoringBackup;
      });

      final repo = ref.read(repositoryProvider);
      final settingsNotifier = ref.read(appSettingsProvider.notifier);
      final result = await BookmarkBackupService.restoreBackup(
        package: package,
        mode: selectedMode,
        repository: repo,
        settingsNotifier: settingsNotifier,
      );

      _invalidateLibraryProviders();

      if (!mounted) return;
      dismissAppModalSheet(context);

      final message = result.mode == BackupRestoreMode.replace
          ? l10n.restoreSuccessReplaced(
              result.bookmarksRestored,
              result.collectionsRestored,
            )
          : l10n.restoreSuccessMerged(
              result.bookmarksRestored,
              result.bookmarksSkipped,
            );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _statusMessage = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.backupError(e.toString()))),
      );
    }
  }

  Future<BackupRestoreMode?> _promptRestoreMode(
    ParsedBackupPackage package,
  ) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.appColors;

    return showGeneralDialog<BackupRestoreMode>(
      context: context,
      barrierDismissible: true,
      barrierLabel: l10n.restoreModeTitle,
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 240),
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        return ScaleTransition(
          scale: animation.drive(
            Tween<double>(begin: 0.85, end: 1.0).chain(
              CurveTween(curve: const Cubic(0.23, 1.0, 0.32, 1.0)),
            ),
          ),
          child: FadeTransition(
            opacity: animation,
            child: child,
          ),
        );
      },
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.of(dialogContext).pop(),
          child: SafeArea(
            child: Center(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {},
                child: Material(
                  color: Colors.transparent,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppDimensions.maxModalWidth,
                    ),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 20),
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: colors.card,
                        borderRadius: BorderRadius.circular(48.0),
                        border: Border.all(
                          color: colors.border,
                          width: 2.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: colors.shadow,
                            offset: const Offset(3.0, 3.0),
                            blurRadius: 0,
                            spreadRadius: 0,
                          ),
                        ],
                      ),
                      padding: const EdgeInsets.all(20),
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Center(
                              child: Container(
                                width: 52,
                                height: 52,
                                decoration: BoxDecoration(
                                  color: AppTheme.primary,
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: colors.onAccent,
                                    width: 2,
                                  ),
                                ),
                                child: Icon(
                                  Icons.restore_page_outlined,
                                  size: 26,
                                  color: colors.onAccent,
                                ),
                              ),
                            ),
                            const SizedBox(height: AppDimensions.paddingMd),
                            Text(
                              l10n.restoreModeTitle,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.w900,
                                color: colors.textPrimary,
                                letterSpacing: -0.3,
                              ),
                            ),
                            const SizedBox(height: AppDimensions.paddingSm),
                            Text(
                              l10n.restoreModeMessage(
                                package.bookmarkCount,
                                package.collectionCount,
                              ),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                color: colors.textSecondary,
                                height: 1.35,
                              ),
                            ),
                            const SizedBox(height: AppDimensions.paddingLg),
                            NeoButton(
                              onPressed: () => Navigator.of(dialogContext)
                                  .pop(BackupRestoreMode.replace),
                              color: colors.dangerSurface,
                              borderRadius: 28.0,
                              borderWidth: AppDimensions.borderWidthMd,
                              padding: const EdgeInsets.all(14.0),
                              child: Row(
                                children: [
                                  Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color: colors.danger,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: colors.onAccent,
                                        width: 1.5,
                                      ),
                                    ),
                                    child: Icon(
                                      Icons.warning_amber_rounded,
                                      color: colors.onAccent,
                                      size: 21,
                                    ),
                                  ),
                                  const SizedBox(width: AppDimensions.paddingMd),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          l10n.restoreModeReplace,
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w800,
                                            color: colors.danger,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          l10n.restoreModeReplaceSubtitle,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w500,
                                            color: colors.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: AppDimensions.paddingMd),
                            NeoButton(
                              onPressed: () => Navigator.of(dialogContext)
                                  .pop(BackupRestoreMode.merge),
                              color: AppTheme.secondary,
                              borderRadius: 28.0,
                              borderWidth: AppDimensions.borderWidthMd,
                              padding: const EdgeInsets.all(14.0),
                              child: Row(
                                children: [
                                  Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color: colors.card,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: colors.border,
                                        width: 1.5,
                                      ),
                                    ),
                                    child: Icon(
                                      Icons.merge_type_rounded,
                                      color: colors.textPrimary,
                                      size: 21,
                                    ),
                                  ),
                                  const SizedBox(width: AppDimensions.paddingMd),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          l10n.restoreModeMerge,
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w800,
                                            color: colors.onAccent,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          l10n.restoreModeMergeSubtitle,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: colors.onAccent
                                                .withValues(alpha: 0.8),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: AppDimensions.paddingMd),
                            NeoButton(
                              onPressed: () =>
                                  Navigator.of(dialogContext).pop(),
                              color: colors.card,
                              borderRadius: 28.0,
                              borderWidth: AppDimensions.borderWidthSm,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              child: Text(
                                l10n.cancel,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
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
            // Drag handle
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
            Row(
              children: [
                if (_showExportFormats && !_isBusy) ...[
                  SizedBox(
                    width: AppDimensions.dialogHeaderButtonSize,
                    height: AppDimensions.dialogHeaderButtonSize,
                    child: NeoButton(
                      onPressed: () => setState(() => _showExportFormats = false),
                      padding: EdgeInsets.zero,
                      color: colors.card,
                      borderRadius: AppDimensions.radiusSm,
                      borderWidth: AppDimensions.borderWidthSm,
                      child: Icon(
                        Icons.arrow_back,
                        size: AppDimensions.dialogHeaderIconSize,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppDimensions.paddingSm),
                ],
                Expanded(
                  child: Text(
                    _showExportFormats
                        ? l10n.chooseExportFormat
                        : l10n.backupAndRestore,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                SizedBox(
                  width: AppDimensions.dialogHeaderButtonSize,
                  height: AppDimensions.dialogHeaderButtonSize,
                  child: NeoButton(
                    onPressed: _isBusy
                        ? null
                        : () => dismissAppModalSheet(context),
                    padding: EdgeInsets.zero,
                    color: colors.card,
                    borderRadius: AppDimensions.radiusSm,
                    borderWidth: AppDimensions.borderWidthSm,
                    child: Icon(
                      Icons.close,
                      size: AppDimensions.dialogHeaderIconSize,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppDimensions.paddingLg),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_isBusy && _statusMessage != null) ...[
                      NeoBox(
                        color: colors.surfaceSubtle,
                        borderRadius: 28.0,
                        borderWidth: AppDimensions.borderWidthSm,
                        shadowOffset: 0,
                        padding: const EdgeInsets.all(AppDimensions.paddingLg),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: colors.textPrimary,
                              ),
                            ),
                            const SizedBox(width: AppDimensions.paddingMd),
                            Expanded(
                              child: Text(
                                _statusMessage!,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ] else if (_showExportFormats) ...[
                      _BackupActionCard(
                        icon: Icons.folder_zip_outlined,
                        iconBgColor: AppTheme.accent,
                        title: l10n.exportFormatZip,
                        subtitle: l10n.exportFormatZipSubtitle,
                        onTap: () => _exportInFormat(BookmarkExportFormat.zip),
                      ),
                      const SizedBox(height: AppDimensions.paddingMd),
                      _BackupActionCard(
                        icon: Icons.data_object_outlined,
                        iconBgColor: AppTheme.primary,
                        title: l10n.exportFormatJson,
                        subtitle: l10n.exportFormatJsonSubtitle,
                        onTap: () => _exportInFormat(BookmarkExportFormat.json),
                      ),
                      const SizedBox(height: AppDimensions.paddingMd),
                      _BackupActionCard(
                        icon: Icons.code_outlined,
                        iconBgColor: AppTheme.secondary,
                        title: l10n.exportFormatHtml,
                        subtitle: l10n.exportFormatHtmlSubtitle,
                        onTap: () => _exportInFormat(BookmarkExportFormat.html),
                      ),
                      const SizedBox(height: AppDimensions.paddingMd),
                      _BackupActionCard(
                        icon: Icons.table_chart_outlined,
                        iconBgColor: colors.surfaceSubtle,
                        title: l10n.exportFormatCsv,
                        subtitle: l10n.exportFormatCsvSubtitle,
                        onTap: () => _exportInFormat(BookmarkExportFormat.csv),
                      ),
                    ] else ...[
                      _BackupActionCard(
                        icon: Icons.upload_file_outlined,
                        iconBgColor: AppTheme.accent,
                        title: l10n.exportBookmarks,
                        subtitle: l10n.exportBookmarksSubtitle,
                        onTap: () {
                          final haptics =
                              ref.read(appSettingsProvider).hapticFeedback;
                          if (haptics) AppHaptics.lightImpact();
                          setState(() => _showExportFormats = true);
                        },
                      ),
                      const SizedBox(height: AppDimensions.paddingMd),
                      _BackupActionCard(
                        icon: Icons.download_outlined,
                        iconBgColor: AppTheme.secondary,
                        title: l10n.importBookmarks,
                        subtitle: l10n.importBookmarksSubtitle,
                        onTap: _importBookmarks,
                      ),
                      const SizedBox(height: AppDimensions.paddingMd),
                      _BackupActionCard(
                        icon: Icons.restore_page_outlined,
                        iconBgColor: AppTheme.primary,
                        title: l10n.restoreFromBackup,
                        subtitle: l10n.restoreFromBackupSubtitle,
                        onTap: _restoreFromBackup,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BackupActionCard extends StatelessWidget {
  final IconData icon;
  final Color iconBgColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _BackupActionCard({
    required this.icon,
    required this.iconBgColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final useDarkBadgeFg = iconBgColor == colors.surfaceSubtle;
    final badgeFg = useDarkBadgeFg ? colors.textPrimary : colors.onAccent;

    return NeoButton(
      onPressed: onTap,
      color: colors.card,
      borderWidth: AppDimensions.borderWidthMd,
      borderRadius: 28.0,
      padding: const EdgeInsets.all(14.0),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: iconBgColor,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: badgeFg,
                width: 1.5,
              ),
            ),
            child: Icon(icon, color: badgeFg, size: 22),
          ),
          const SizedBox(width: AppDimensions.paddingMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppDimensions.paddingSm),
          Icon(Icons.chevron_right, color: colors.textSecondary),
        ],
      ),
    );
  }
}
