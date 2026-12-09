enum UpdateCheckStatus {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  installing,
  error,
}

class AppUpdateAsset {
  final String name;
  final String downloadUrl;
  final int size;
  final String? sha256;

  const AppUpdateAsset({
    required this.name,
    required this.downloadUrl,
    required this.size,
    this.sha256,
  });

  AppUpdateAsset copyWith({
    String? name,
    String? downloadUrl,
    int? size,
    String? sha256,
  }) {
    return AppUpdateAsset(
      name: name ?? this.name,
      downloadUrl: downloadUrl ?? this.downloadUrl,
      size: size ?? this.size,
      sha256: sha256 ?? this.sha256,
    );
  }
}

class AppUpdateRelease {
  final String tagName;
  final String version;
  final String name;
  final String body;
  final String htmlUrl;
  final DateTime? publishedAt;
  final bool prerelease;
  final List<AppUpdateAsset> assets;

  const AppUpdateRelease({
    required this.tagName,
    required this.version,
    required this.name,
    required this.body,
    required this.htmlUrl,
    required this.publishedAt,
    required this.prerelease,
    required this.assets,
  });

  AppUpdateRelease copyWith({
    List<AppUpdateAsset>? assets,
  }) {
    return AppUpdateRelease(
      tagName: tagName,
      version: version,
      name: name,
      body: body,
      htmlUrl: htmlUrl,
      publishedAt: publishedAt,
      prerelease: prerelease,
      assets: assets ?? this.assets,
    );
  }
}

const _unset = Object();

class AppUpdateState {
  final bool initialized;
  final bool autoCheckEnabled;
  final String repository;
  final String? skippedVersion;
  final UpdateCheckStatus status;
  final AppUpdateRelease? availableRelease;
  final AppUpdateAsset? selectedAsset;
  final int downloadedBytes;
  final int totalBytes;
  final String? errorMessage;
  final DateTime? lastCheckedAt;

  const AppUpdateState({
    required this.initialized,
    required this.autoCheckEnabled,
    required this.repository,
    required this.skippedVersion,
    required this.status,
    required this.availableRelease,
    required this.selectedAsset,
    required this.downloadedBytes,
    required this.totalBytes,
    required this.errorMessage,
    required this.lastCheckedAt,
  });

  double? get downloadProgress {
    if (totalBytes <= 0) {
      return null;
    }
    return (downloadedBytes / totalBytes).clamp(0.0, 1.0);
  }

  AppUpdateState copyWith({
    bool? initialized,
    bool? autoCheckEnabled,
    String? repository,
    Object? skippedVersion = _unset,
    UpdateCheckStatus? status,
    Object? availableRelease = _unset,
    Object? selectedAsset = _unset,
    int? downloadedBytes,
    int? totalBytes,
    Object? errorMessage = _unset,
    Object? lastCheckedAt = _unset,
  }) {
    return AppUpdateState(
      initialized: initialized ?? this.initialized,
      autoCheckEnabled: autoCheckEnabled ?? this.autoCheckEnabled,
      repository: repository ?? this.repository,
      skippedVersion: identical(skippedVersion, _unset) ? this.skippedVersion : skippedVersion as String?,
      status: status ?? this.status,
      availableRelease: identical(availableRelease, _unset) ? this.availableRelease : availableRelease as AppUpdateRelease?,
      selectedAsset: identical(selectedAsset, _unset) ? this.selectedAsset : selectedAsset as AppUpdateAsset?,
      downloadedBytes: downloadedBytes ?? this.downloadedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      errorMessage: identical(errorMessage, _unset) ? this.errorMessage : errorMessage as String?,
      lastCheckedAt: identical(lastCheckedAt, _unset) ? this.lastCheckedAt : lastCheckedAt as DateTime?,
    );
  }
}
