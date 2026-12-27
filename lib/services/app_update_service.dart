import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../config/app_config.dart';

/// Metadata for the latest GitHub release.
class AppUpdateRelease {
  final String tagName;
  final String version;
  final String name;
  final String releaseNotes;
  final String htmlUrl;
  final String? apkDownloadUrl;
  final String? apkFileName;
  final int? apkSizeBytes;

  const AppUpdateRelease({
    required this.tagName,
    required this.version,
    required this.name,
    required this.releaseNotes,
    required this.htmlUrl,
    this.apkDownloadUrl,
    this.apkFileName,
    this.apkSizeBytes,
  });

  factory AppUpdateRelease.fromGitHubJson(Map<String, dynamic> json) {
    final rawTag = (json['tag_name'] as String? ?? '').trim();
    final normalizedVersion = AppUpdateService.normalizeVersion(rawTag);

    String? apkUrl;
    String? apkName;
    int? apkSize;

    final assets = json['assets'];
    if (assets is List) {
      for (final asset in assets) {
        if (asset is! Map<String, dynamic>) continue;
        final name = (asset['name'] as String? ?? '').trim();
        final url = (asset['browser_download_url'] as String? ?? '').trim();
        if (name.toLowerCase().endsWith('.apk') && url.isNotEmpty) {
          apkName = name;
          apkUrl = url;
          apkSize = (asset['size'] as num?)?.toInt();
          break;
        }
      }
    }

    return AppUpdateRelease(
      tagName: rawTag,
      version: normalizedVersion,
      name: (json['name'] as String? ?? rawTag).trim(),
      releaseNotes: (json['body'] as String? ?? '').trim(),
      htmlUrl: (json['html_url'] as String? ?? '').trim(),
      apkDownloadUrl: apkUrl,
      apkFileName: apkName,
      apkSizeBytes: apkSize,
    );
  }
}

/// Result of comparing the installed app version with the latest GitHub release.
class AppUpdateCheckResult {
  final String currentVersion;
  final AppUpdateRelease release;
  final bool hasUpdate;

  const AppUpdateCheckResult({
    required this.currentVersion,
    required this.release,
    required this.hasUpdate,
  });
}

enum AppUpdateErrorType {
  network,
  noApkAsset,
  downloadFailed,
  installFailed,
}

class AppUpdateException implements Exception {
  final AppUpdateErrorType type;
  final String message;

  const AppUpdateException(this.type, this.message);

  @override
  String toString() => 'AppUpdateException($type): $message';
}

class AppUpdateCancelledException implements Exception {
  const AppUpdateCancelledException();
}

/// Checks GitHub Releases for updates, downloads APKs with progress, and hands
/// off installation to the Android package installer.
class AppUpdateService {
  static const MethodChannel _appControlChannel =
      MethodChannel('app.savelater/app_control');
  static const Duration _requestTimeout = Duration(seconds: 15);

  final http.Client _client;
  final bool _ownsClient;
  final Future<Directory> Function() _tempDirectoryProvider;

  AppUpdateService({
    http.Client? client,
    Future<Directory> Function()? tempDirectoryProvider,
  })  : _client = client ?? http.Client(),
        _ownsClient = client == null,
        _tempDirectoryProvider =
            tempDirectoryProvider ?? getTemporaryDirectory;

  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }

  /// Strips leading `v`/`V`, build metadata (`+...`), and whitespace.
  static String normalizeVersion(String raw) {
    var v = raw.trim();
    if (v.startsWith('v') || v.startsWith('V')) {
      v = v.substring(1);
    }
    final plusIndex = v.indexOf('+');
    if (plusIndex != -1) {
      v = v.substring(0, plusIndex);
    }
    return v.trim();
  }

  /// Parses `major.minor.patch` (ignoring any `-prerelease` suffix) into 3 ints.
  static List<int> parseSemver(String raw) {
    var core = normalizeVersion(raw);
    final dashIndex = core.indexOf('-');
    if (dashIndex != -1) {
      core = core.substring(0, dashIndex);
    }
    final parts = core.split('.');
    int partAt(int idx) {
      if (idx >= parts.length) return 0;
      return int.tryParse(parts[idx].replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    }

    return [partAt(0), partAt(1), partAt(2)];
  }

  /// Returns `true` if [latest] is strictly newer than [current].
  static bool isNewerVersion(String latest, String current) {
    final latestParts = parseSemver(latest);
    final currentParts = parseSemver(current);
    for (var i = 0; i < 3; i++) {
      if (latestParts[i] > currentParts[i]) return true;
      if (latestParts[i] < currentParts[i]) return false;
    }
    return false;
  }

  /// Queries GitHub's latest release endpoint and compares with [currentVersion].
  Future<AppUpdateCheckResult> checkForUpdate({
    required String currentVersion,
    String? githubRepo,
  }) async {
    final repo = (githubRepo ?? AppConfig.githubRepo).trim();
    final uri = Uri.parse('https://api.github.com/repos/$repo/releases/latest');

    final http.Response response;
    try {
      response = await _client.get(
        uri,
        headers: const {
          'Accept': 'application/vnd.github+json',
          'X-GitHub-Api-Version': '2022-11-28',
        },
      ).timeout(_requestTimeout);
    } catch (e) {
      throw AppUpdateException(
        AppUpdateErrorType.network,
        'Failed to reach GitHub: $e',
      );
    }

    if (response.statusCode != 200) {
      throw AppUpdateException(
        AppUpdateErrorType.network,
        'GitHub returned HTTP ${response.statusCode}',
      );
    }

    final dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (e) {
      throw AppUpdateException(
        AppUpdateErrorType.network,
        'Invalid release response: $e',
      );
    }

    if (decoded is! Map<String, dynamic>) {
      throw const AppUpdateException(
        AppUpdateErrorType.network,
        'Unexpected release payload format',
      );
    }

    final release = AppUpdateRelease.fromGitHubJson(decoded);
    final normalizedCurrent = normalizeVersion(currentVersion);
    final hasUpdate = isNewerVersion(release.version, normalizedCurrent);

    return AppUpdateCheckResult(
      currentVersion: normalizedCurrent,
      release: release,
      hasUpdate: hasUpdate,
    );
  }

  /// Downloads the release `.apk` into `<tempDir>/updates/` and returns the [File].
  Future<File> downloadApk({
    required AppUpdateRelease release,
    required void Function(int receivedBytes, int totalBytes) onProgress,
    bool Function()? isCancelled,
  }) async {
    final downloadUrl = release.apkDownloadUrl;
    final downloadUri = downloadUrl == null ? null : Uri.tryParse(downloadUrl);
    if (downloadUrl == null ||
        downloadUrl.isEmpty ||
        downloadUri == null ||
        downloadUri.scheme.toLowerCase() != 'https' ||
        downloadUri.host.isEmpty) {
      throw const AppUpdateException(
        AppUpdateErrorType.noApkAsset,
        'No valid HTTPS APK asset attached to this release.',
      );
    }

    final tempDir = await _tempDirectoryProvider();
    final updatesDir = Directory('${tempDir.path}${Platform.pathSeparator}updates');
    if (await updatesDir.exists()) {
      await for (final entity in updatesDir.list()) {
        if (entity is File && entity.path.toLowerCase().endsWith('.apk')) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } else {
      await updatesDir.create(recursive: true);
    }

    final rawName = release.apkFileName ?? 'save-later-${release.version}.apk';
    final safeName = rawName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final targetFile = File('${updatesDir.path}${Platform.pathSeparator}$safeName');

    IOSink? sink;
    try {
      final request = http.Request('GET', downloadUri);
      final streamedResponse = await _client.send(request).timeout(_requestTimeout);
      if (streamedResponse.statusCode < 200 ||
          streamedResponse.statusCode >= 300) {
        throw AppUpdateException(
          AppUpdateErrorType.downloadFailed,
          'Download returned HTTP ${streamedResponse.statusCode}',
        );
      }

      final totalBytes =
          streamedResponse.contentLength ?? release.apkSizeBytes ?? 0;
      var receivedBytes = 0;

      final fileSink = targetFile.openWrite();
      sink = fileSink;
      await for (final chunk in streamedResponse.stream.timeout(_requestTimeout)) {
        if (isCancelled?.call() == true) {
          await fileSink.close();
          sink = null;
          if (await targetFile.exists()) {
            await targetFile.delete();
          }
          throw const AppUpdateCancelledException();
        }
        fileSink.add(chunk);
        receivedBytes += chunk.length;
        onProgress(receivedBytes, totalBytes);
      }

      await fileSink.flush();
      await fileSink.close();
      sink = null;
      return targetFile;
    } on AppUpdateCancelledException {
      rethrow;
    } on AppUpdateException {
      rethrow;
    } catch (e) {
      if (sink != null) {
        try {
          await sink.close();
        } catch (_) {}
      }
      if (await targetFile.exists()) {
        try {
          await targetFile.delete();
        } catch (_) {}
      }
      throw AppUpdateException(
        AppUpdateErrorType.downloadFailed,
        'Failed to download APK: $e',
      );
    }
  }

  /// Checks whether the app can launch the Android package installer directly.
  Future<bool> canRequestPackageInstalls() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      final result = await _appControlChannel
          .invokeMethod<bool>('canRequestPackageInstalls');
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Opens Android's "Install unknown apps" permission screen for this app.
  Future<void> openInstallPermissionSettings() async {
    if (kIsWeb || !Platform.isAndroid) return;
    await _appControlChannel.invokeMethod<void>('openInstallPermissionSettings');
  }

  /// Hands the downloaded [apkFile] to Android's package installer.
  Future<void> installApk(File apkFile) async {
    if (kIsWeb || !Platform.isAndroid) {
      throw const AppUpdateException(
        AppUpdateErrorType.installFailed,
        'APK installation is only supported on Android.',
      );
    }
    try {
      await _appControlChannel.invokeMethod<bool>(
        'installApk',
        {'filePath': apkFile.path},
      );
    } catch (e) {
      throw AppUpdateException(
        AppUpdateErrorType.installFailed,
        'Could not launch package installer: $e',
      );
    }
  }
}
