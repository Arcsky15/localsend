import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:localsend_app/model/update_info.dart';
import 'package:localsend_app/provider/persistence_provider.dart';
import 'package:localsend_app/provider/version_provider.dart';
import 'package:localsend_app/util/native/app_updater.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:logging/logging.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _logger = Logger('UpdateService');

const _autoCheckKey = 'ls_auto_update_check';
const _repoKey = 'ls_auto_update_repo';
const _skippedVersionKey = 'ls_auto_update_skipped_version';

final updateProvider = NotifierProvider<UpdateService, AppUpdateState>((ref) {
  return UpdateService(
    isPortableMode: ref.read(persistenceProvider).isPortableMode(),
    getCurrentVersion: () async => (await ref.future(versionProvider)).version,
  );
});

class UpdateService extends PureNotifier<AppUpdateState> {
  final bool _isPortableMode;
  final Future<String> Function() _getCurrentVersion;
  final Future<SharedPreferences> Function() _getPrefs;
  final String? _apiBaseUrl;

  bool _cancelRequested = false;

  UpdateService({
    required bool isPortableMode,
    required Future<String> Function() getCurrentVersion,
    Future<SharedPreferences> Function()? getPrefs,
    String? apiBaseUrl,
  }) : _isPortableMode = isPortableMode,
       _getCurrentVersion = getCurrentVersion,
       _getPrefs = getPrefs ?? SharedPreferences.getInstance,
       _apiBaseUrl = apiBaseUrl;

  bool get isPortableMode => _isPortableMode;

  @override
  AppUpdateState init() {
    return AppUpdateState(
      initialized: false,
      autoCheckEnabled: checkPlatform([TargetPlatform.windows]),
      repository: normalizeGitHubRepository(defaultUpdateRepository) ?? 'Arcsky15/localsend',
      skippedVersion: null,
      status: UpdateCheckStatus.idle,
      availableRelease: null,
      selectedAsset: null,
      downloadedBytes: 0,
      totalBytes: 0,
      errorMessage: null,
      lastCheckedAt: null,
    );
  }

  Future<void> ensureInitialized() async {
    if (state.initialized) {
      return;
    }
    try {
      final prefs = await _getPrefs();
      final savedAutoCheck = prefs.getBool(_autoCheckKey);
      final savedRepo = prefs.getString(_repoKey);
      final normalizedRepo = savedRepo != null ? normalizeGitHubRepository(savedRepo) : null;
      final skippedVersion = prefs.getString(_skippedVersionKey);
      state = state.copyWith(
        initialized: true,
        autoCheckEnabled: savedAutoCheck ?? checkPlatform([TargetPlatform.windows]),
        repository: normalizedRepo ?? state.repository,
        skippedVersion: skippedVersion,
      );
    } catch (e) {
      _logger.warning('Failed to load update preferences: $e');
      state = state.copyWith(initialized: true);
    }
  }

  Future<void> setAutoCheckEnabled(bool enabled) async {
    await ensureInitialized();
    final prefs = await _getPrefs();
    await prefs.setBool(_autoCheckKey, enabled);
    state = state.copyWith(autoCheckEnabled: enabled);
  }

  Future<bool> setRepository(String rawInput) async {
    await ensureInitialized();
    final normalized = normalizeGitHubRepository(rawInput);
    if (normalized == null) {
      return false;
    }
    final prefs = await _getPrefs();
    await prefs.setString(_repoKey, normalized);
    state = state.copyWith(
      repository: normalized,
      status: UpdateCheckStatus.idle,
      availableRelease: null,
      selectedAsset: null,
      errorMessage: null,
    );
    return true;
  }

  Future<void> resetRepository() async {
    await ensureInitialized();
    final defaultRepo = normalizeGitHubRepository(defaultUpdateRepository) ?? 'Arcsky15/localsend';
    final prefs = await _getPrefs();
    await prefs.remove(_repoKey);
    state = state.copyWith(
      repository: defaultRepo,
      status: UpdateCheckStatus.idle,
      availableRelease: null,
      selectedAsset: null,
      errorMessage: null,
    );
  }

  Future<void> skipVersion(String version) async {
    await ensureInitialized();
    final prefs = await _getPrefs();
    await prefs.setString(_skippedVersionKey, version);
    state = state.copyWith(skippedVersion: version);
  }

  /// Checks GitHub Releases for a newer version.
  /// Returns the newer [AppUpdateRelease] if found, or `null` when up to date or failed.
  Future<AppUpdateRelease?> checkForUpdates({bool manual = false}) async {
    await ensureInitialized();
    final isBusy =
        state.status == UpdateCheckStatus.checking ||
        state.status == UpdateCheckStatus.downloading ||
        state.status == UpdateCheckStatus.installing;
    if (isBusy) {
      return state.availableRelease;
    }

    state = state.copyWith(
      status: UpdateCheckStatus.checking,
      errorMessage: null,
      downloadedBytes: 0,
      totalBytes: 0,
    );

    try {
      final currentVersion = await _getCurrentVersion();
      final latestRelease = await fetchLatestGitHubRelease(
        repository: state.repository,
        apiBaseUrl: _apiBaseUrl,
      );

      final isNewer = isNewerReleaseVersion(latestRelease.version, currentVersion);
      if (!isNewer) {
        state = state.copyWith(
          status: UpdateCheckStatus.upToDate,
          availableRelease: null,
          selectedAsset: null,
          errorMessage: null,
          lastCheckedAt: DateTime.now(),
        );
        return null;
      }

      final asset = checkPlatform([TargetPlatform.windows]) ? selectWindowsAsset(latestRelease, isPortable: _isPortableMode) : null;

      state = state.copyWith(
        status: UpdateCheckStatus.available,
        availableRelease: latestRelease,
        selectedAsset: asset,
        errorMessage: null,
        lastCheckedAt: DateTime.now(),
      );
      return latestRelease;
    } catch (e) {
      _logger.warning('Update check failed: $e');
      state = state.copyWith(
        status: manual ? UpdateCheckStatus.error : UpdateCheckStatus.idle,
        errorMessage: manual ? e.toString() : null,
        lastCheckedAt: DateTime.now(),
      );
      return null;
    }
  }

  void cancelDownload() {
    if (state.status == UpdateCheckStatus.downloading) {
      _cancelRequested = true;
    }
  }

  Future<void> downloadAndInstallUpdate() async {
    final asset = state.selectedAsset;
    if (asset == null) {
      return;
    }
    if (state.status == UpdateCheckStatus.downloading || state.status == UpdateCheckStatus.installing) {
      return;
    }

    _cancelRequested = false;
    state = state.copyWith(
      status: UpdateCheckStatus.downloading,
      downloadedBytes: 0,
      totalBytes: asset.size,
      errorMessage: null,
    );

    try {
      final File downloadedFile = await downloadUpdateAsset(
        asset: asset,
        onProgress: (received, total) {
          state = state.copyWith(
            downloadedBytes: received,
            totalBytes: total > 0 ? total : asset.size,
          );
        },
        isCancelled: () => _cancelRequested,
      );

      state = state.copyWith(
        status: UpdateCheckStatus.installing,
        errorMessage: null,
      );

      await launchWindowsUpdateAndExit(
        downloadedFile: downloadedFile,
        isPortable: _isPortableMode,
      );
    } on UpdateCancelledException {
      state = state.copyWith(
        status: UpdateCheckStatus.available,
        downloadedBytes: 0,
        totalBytes: 0,
        errorMessage: null,
      );
    } catch (e) {
      _logger.warning('Failed to download/install update: $e');
      state = state.copyWith(
        status: UpdateCheckStatus.error,
        errorMessage: e.toString(),
      );
    }
  }
}
