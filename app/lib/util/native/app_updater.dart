import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:localsend_app/model/update_info.dart';
import 'package:localsend_app/util/native/exit_helper.dart';
import 'package:localsend_app/util/native/windows_tls_helper.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

final _logger = Logger('AppUpdater');

/// Default GitHub repository (`owner/repo`) used for checking updates.
/// Can be overridden at compile time with `--dart-define=UPDATE_REPO=owner/repo`.
const defaultUpdateRepository = String.fromEnvironment(
  'UPDATE_REPO',
  defaultValue: 'Arcsky15/localsend',
);

const _githubApiBaseUrl = 'https://api.github.com';
const _userAgent = 'LocalSend-AutoUpdater';
final _repoPattern = RegExp(r'^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$');
final _sha256HexPattern = RegExp(r'^[0-9a-fA-F]{64}$');

class UpdateCancelledException implements Exception {
  const UpdateCancelledException();

  @override
  String toString() => 'Update download cancelled';
}

class UpdateException implements Exception {
  final String message;

  const UpdateException(this.message);

  @override
  String toString() => message;
}

/// Normalizes a GitHub repository input such as `owner/repo` or
/// `https://github.com/owner/repo(.git)` into `owner/repo`.
/// Returns `null` if the input is invalid.
String? normalizeGitHubRepository(String raw) {
  var value = raw.trim();
  if (value.isEmpty) {
    return null;
  }

  final uri = Uri.tryParse(value);
  if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) {
    if (uri.host.toLowerCase() != 'github.com') {
      return null;
    }
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.length < 2) {
      return null;
    }
    value = '${segments[0]}/${segments[1]}';
  } else if (value.toLowerCase().startsWith('github.com/')) {
    final segments = value.substring('github.com/'.length).split('/').where((s) => s.isNotEmpty).toList();
    if (segments.length < 2) {
      return null;
    }
    value = '${segments[0]}/${segments[1]}';
  }

  if (value.endsWith('/')) {
    value = value.substring(0, value.length - 1);
  }
  if (value.toLowerCase().endsWith('.git')) {
    value = value.substring(0, value.length - 4);
  }

  if (!_repoPattern.hasMatch(value)) {
    return null;
  }
  return value;
}

/// Strips leading `v`/`V` prefix and build metadata (`+...`) from a version string.
String normalizeVersionTag(String raw) {
  var value = raw.trim();
  if (value.startsWith('v') || value.startsWith('V')) {
    value = value.substring(1);
  }
  final plusIndex = value.indexOf('+');
  if (plusIndex != -1) {
    value = value.substring(0, plusIndex);
  }
  return value.trim();
}

/// Returns `true` when [candidate] represents a strictly newer semver release than [current].
bool isNewerReleaseVersion(String candidate, String current) {
  final parsedCandidate = _ParsedVersion.tryParse(candidate);
  final parsedCurrent = _ParsedVersion.tryParse(current);
  if (parsedCandidate == null || parsedCurrent == null) {
    return false;
  }
  return parsedCandidate.compareTo(parsedCurrent) > 0;
}

class _ParsedVersion implements Comparable<_ParsedVersion> {
  final List<int> core;
  final List<String> prerelease;

  const _ParsedVersion(this.core, this.prerelease);

  static _ParsedVersion? tryParse(String raw) {
    final normalized = normalizeVersionTag(raw);
    if (normalized.isEmpty) {
      return null;
    }

    final dashIndex = normalized.indexOf('-');
    final coreStr = dashIndex == -1 ? normalized : normalized.substring(0, dashIndex);
    final preStr = dashIndex == -1 ? '' : normalized.substring(dashIndex + 1);

    final coreParts = coreStr.split('.');
    if (coreParts.isEmpty) {
      return null;
    }

    final core = <int>[];
    for (final part in coreParts) {
      final parsed = int.tryParse(part);
      if (parsed == null || parsed < 0) {
        return null;
      }
      core.add(parsed);
    }

    final prerelease = preStr.isEmpty ? const <String>[] : preStr.split('.').where((s) => s.isNotEmpty).toList();
    return _ParsedVersion(core, prerelease);
  }

  @override
  int compareTo(_ParsedVersion other) {
    final maxLen = core.length > other.core.length ? core.length : other.core.length;
    for (var i = 0; i < maxLen; i++) {
      final a = i < core.length ? core[i] : 0;
      final b = i < other.core.length ? other.core[i] : 0;
      if (a != b) {
        return a.compareTo(b);
      }
    }

    if (prerelease.isEmpty && other.prerelease.isEmpty) {
      return 0;
    }
    if (prerelease.isEmpty) {
      return 1; // Stable release is newer than prerelease of same core version.
    }
    if (other.prerelease.isEmpty) {
      return -1;
    }

    final minPre = prerelease.length < other.prerelease.length ? prerelease.length : other.prerelease.length;
    for (var i = 0; i < minPre; i++) {
      final a = prerelease[i];
      final b = other.prerelease[i];
      if (a == b) {
        continue;
      }
      final aNum = int.tryParse(a);
      final bNum = int.tryParse(b);
      if (aNum != null && bNum != null) {
        return aNum.compareTo(bNum);
      }
      if (aNum != null) {
        return -1;
      }
      if (bNum != null) {
        return 1;
      }
      return a.compareTo(b);
    }
    return prerelease.length.compareTo(other.prerelease.length);
  }
}

AppUpdateRelease parseGitHubReleaseJson(Map<String, dynamic> json) {
  final tagName = (json['tag_name'] as String?)?.trim() ?? '';
  if (tagName.isEmpty) {
    throw const UpdateException('GitHub release response is missing tag_name.');
  }

  final rawAssets = (json['assets'] as List?) ?? const [];
  final assets = <AppUpdateAsset>[];
  for (final item in rawAssets) {
    if (item is! Map<String, dynamic>) {
      continue;
    }
    final name = (item['name'] as String?)?.trim() ?? '';
    final downloadUrl = (item['browser_download_url'] as String?)?.trim() ?? '';
    final size = (item['size'] as num?)?.toInt() ?? 0;
    if (name.isEmpty || downloadUrl.isEmpty) {
      continue;
    }
    String? digestSha256;
    final rawDigest = (item['digest'] as String?)?.trim();
    if (rawDigest != null && rawDigest.toLowerCase().startsWith('sha256:')) {
      final candidate = rawDigest.substring('sha256:'.length).trim().toLowerCase();
      if (_sha256HexPattern.hasMatch(candidate)) {
        digestSha256 = candidate;
      }
    }
    assets.add(
      AppUpdateAsset(
        name: name,
        downloadUrl: downloadUrl,
        size: size,
        sha256: digestSha256,
      ),
    );
  }

  return AppUpdateRelease(
    tagName: tagName,
    version: normalizeVersionTag(tagName),
    name: ((json['name'] as String?)?.trim().isNotEmpty ?? false) ? (json['name'] as String).trim() : tagName,
    body: ((json['body'] as String?) ?? '').trim(),
    htmlUrl: (json['html_url'] as String?)?.trim() ?? '',
    publishedAt: DateTime.tryParse((json['published_at'] as String?) ?? ''),
    prerelease: (json['prerelease'] as bool?) ?? false,
    assets: assets,
  );
}

/// Parses standard `SHA256SUMS.txt` content (`<hex>  <filename>` or `<hex> *<filename>`).
Map<String, String> parseSha256Sums(String content) {
  final result = <String, String>{};
  for (final rawLine in const LineSplitter().convert(content)) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) {
      continue;
    }
    final match = RegExp(r'^([0-9a-fA-F]{64})\s+\*?(.+)$').firstMatch(line);
    if (match != null) {
      final hash = match.group(1)!.toLowerCase();
      final fileName = p.basename(match.group(2)!.trim());
      if (fileName.isNotEmpty) {
        result[fileName.toLowerCase()] = hash;
      }
    }
  }
  return result;
}

bool isWindowsArm64() {
  if (!Platform.isWindows) {
    return false;
  }
  final arch = (Platform.environment['PROCESSOR_ARCHITEW6432'] ?? Platform.environment['PROCESSOR_ARCHITECTURE'] ?? '').toUpperCase();
  return arch.contains('ARM64');
}

/// Selects the matching Windows installer (`.exe`) or portable archive (`.zip`)
/// while excluding `LocalSend-CLI-*` binaries.
AppUpdateAsset? selectWindowsAsset(
  AppUpdateRelease release, {
  required bool isPortable,
  bool? isArm64,
}) {
  final arm64 = isArm64 ?? isWindowsArm64();
  final candidates = release.assets.where((asset) {
    final lower = asset.name.toLowerCase();
    return lower.contains('windows') && !lower.contains('-cli-') && !lower.startsWith('localsend-cli');
  }).toList();

  if (candidates.isEmpty) {
    return null;
  }

  AppUpdateAsset? firstWhereOrNull(bool Function(AppUpdateAsset asset) test) {
    for (final asset in candidates) {
      if (test(asset)) {
        return asset;
      }
    }
    return null;
  }

  if (isPortable) {
    if (arm64) {
      return firstWhereOrNull((a) => a.name.toLowerCase().contains('arm-64') && a.name.toLowerCase().endsWith('.zip')) ??
          firstWhereOrNull((a) => a.name.toLowerCase().contains('x86-64') && a.name.toLowerCase().endsWith('.zip'));
    }
    return firstWhereOrNull((a) => a.name.toLowerCase().contains('x86-64') && a.name.toLowerCase().endsWith('.zip')) ??
        firstWhereOrNull((a) => a.name.toLowerCase().endsWith('.zip'));
  }

  if (arm64) {
    return firstWhereOrNull((a) => a.name.toLowerCase().contains('arm-64') && a.name.toLowerCase().endsWith('.exe')) ??
        firstWhereOrNull((a) => a.name.toLowerCase().contains('x86-64') && a.name.toLowerCase().endsWith('.exe'));
  }

  return firstWhereOrNull((a) => a.name.toLowerCase().contains('x86-64') && a.name.toLowerCase().endsWith('.exe')) ??
      firstWhereOrNull((a) => a.name.toLowerCase().endsWith('.exe'));
}

Future<AppUpdateRelease> fetchLatestGitHubRelease({
  required String repository,
  String? apiBaseUrl,
  HttpClient? httpClient,
}) async {
  final normalizedRepo = normalizeGitHubRepository(repository);
  if (normalizedRepo == null) {
    throw UpdateException('Invalid GitHub repository: $repository');
  }

  final client = httpClient ?? createUpdaterHttpClient();
  final ownClient = httpClient == null;
  client.connectionTimeout = const Duration(seconds: 15);

  try {
    final base = (apiBaseUrl ?? _githubApiBaseUrl).replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$base/repos/$normalizedRepo/releases/latest');
    final request = await client.getUrl(uri).timeout(const Duration(seconds: 15));
    request.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
    request.headers.set('X-GitHub-Api-Version', '2022-11-28');
    request.headers.set(HttpHeaders.userAgentHeader, _userAgent);

    final response = await request.close().timeout(const Duration(seconds: 20));
    final body = await response.transform(utf8.decoder).join().timeout(const Duration(seconds: 20));

    if (response.statusCode == HttpStatus.notFound) {
      throw UpdateException('No published releases found in $normalizedRepo.');
    }
    if (response.statusCode == HttpStatus.forbidden || response.statusCode == HttpStatus.tooManyRequests) {
      throw const UpdateException('GitHub API rate limit exceeded. Please try again later.');
    }
    if (response.statusCode != HttpStatus.ok) {
      throw UpdateException('GitHub API returned HTTP ${response.statusCode}.');
    }

    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw const UpdateException('Unexpected GitHub API response format.');
    }

    var release = parseGitHubReleaseJson(decoded);
    release = await _attachSha256SumsIfAvailable(release: release, client: client);
    return release;
  } finally {
    if (ownClient) {
      client.close(force: true);
    }
  }
}

Future<AppUpdateRelease> _attachSha256SumsIfAvailable({
  required AppUpdateRelease release,
  required HttpClient client,
}) async {
  final needsHashes = release.assets.any((a) => a.sha256 == null);
  if (!needsHashes) {
    return release;
  }

  AppUpdateAsset? checksumAsset;
  for (final asset in release.assets) {
    final lower = asset.name.toLowerCase();
    if (lower == 'sha256sums.txt' || lower == 'sha256sums') {
      checksumAsset = asset;
      break;
    }
  }
  if (checksumAsset == null) {
    return release;
  }

  try {
    final uri = Uri.parse(checksumAsset.downloadUrl);
    if (!_isAllowedDownloadUri(uri)) {
      return release;
    }
    final request = await client.getUrl(uri).timeout(const Duration(seconds: 15));
    request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
    final response = await request.close().timeout(const Duration(seconds: 15));
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      return release;
    }
    final content = await response.transform(utf8.decoder).join().timeout(const Duration(seconds: 15));
    final sums = parseSha256Sums(content);
    if (sums.isEmpty) {
      return release;
    }

    return release.copyWith(
      assets: release.assets.map((asset) {
        if (asset.sha256 != null) {
          return asset;
        }
        final hash = sums[asset.name.toLowerCase()];
        return hash == null ? asset : asset.copyWith(sha256: hash);
      }).toList(),
    );
  } catch (e) {
    _logger.warning('Could not fetch SHA256SUMS asset: $e');
    return release;
  }
}

bool _isAllowedDownloadUri(Uri uri) {
  if (uri.scheme == 'https') {
    return true;
  }
  return uri.scheme == 'http' && (uri.host == '127.0.0.1' || uri.host == 'localhost');
}

/// Downloads [asset] into [targetDir] (or a temporary update folder) and verifies its SHA-256 hash when provided.
Future<File> downloadUpdateAsset({
  required AppUpdateAsset asset,
  Directory? targetDir,
  void Function(int received, int total)? onProgress,
  bool Function()? isCancelled,
  HttpClient? httpClient,
}) async {
  final uri = Uri.parse(asset.downloadUrl);
  if (!_isAllowedDownloadUri(uri)) {
    throw UpdateException('Refusing insecure update URL: ${asset.downloadUrl}');
  }

  final safeName = p.basename(asset.name).trim();
  if (safeName.isEmpty || safeName == '.' || safeName == '..') {
    throw UpdateException('Invalid update asset file name: ${asset.name}');
  }

  final dir = targetDir ?? Directory(p.join((await getTemporaryDirectory()).path, 'localsend_update'));
  if (!dir.existsSync()) {
    await dir.create(recursive: true);
  }

  final partFile = File(p.join(dir.path, '$safeName.part'));
  final finalFile = File(p.join(dir.path, safeName));
  if (partFile.existsSync()) {
    await partFile.delete();
  }

  final client = httpClient ?? createUpdaterHttpClient();
  final ownClient = httpClient == null;
  client.connectionTimeout = const Duration(seconds: 20);

  IOSink? sink;
  try {
    final request = await client.getUrl(uri).timeout(const Duration(seconds: 20));
    request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
    request.followRedirects = true;
    request.maxRedirects = 5;

    final response = await request.close().timeout(const Duration(seconds: 30));
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      throw UpdateException('Download failed with HTTP ${response.statusCode}.');
    }

    final totalBytes = response.contentLength > 0 ? response.contentLength : asset.size;
    var receivedBytes = 0;

    sink = partFile.openWrite();
    await for (final chunk in response) {
      if (isCancelled?.call() == true) {
        throw const UpdateCancelledException();
      }
      sink.add(chunk);
      receivedBytes += chunk.length;
      onProgress?.call(receivedBytes, totalBytes);
    }

    await sink.flush();
    await sink.close();
    sink = null;

    if (receivedBytes <= 0) {
      throw const UpdateException('Downloaded update file is empty.');
    }

    final expectedSha256 = asset.sha256?.trim().toLowerCase();
    if (expectedSha256 != null && expectedSha256.isNotEmpty) {
      final digest = await sha256.bind(partFile.openRead()).first;
      final actualSha256 = digest.toString().toLowerCase();
      if (actualSha256 != expectedSha256) {
        throw UpdateException('Checksum verification failed (expected $expectedSha256, got $actualSha256).');
      }
    }

    if (finalFile.existsSync()) {
      await finalFile.delete();
    }
    return await partFile.rename(finalFile.path);
  } catch (_) {
    try {
      await sink?.close();
    } catch (e) {
      _logger.fine('Closing partial download sink failed: $e');
    }
    if (partFile.existsSync()) {
      try {
        await partFile.delete();
      } catch (e) {
        _logger.fine('Deleting partial download file failed: $e');
      }
    }
    rethrow;
  } finally {
    if (ownClient) {
      client.close(force: true);
    }
  }
}

/// Launches the downloaded Windows update package and exits the current LocalSend instance.
Future<void> launchWindowsUpdateAndExit({
  required File downloadedFile,
  required bool isPortable,
}) async {
  if (!Platform.isWindows) {
    throw const UpdateException('Automatic in-app installation is only supported on Windows.');
  }

  if (!downloadedFile.existsSync()) {
    throw UpdateException('Downloaded update file not found: ${downloadedFile.path}');
  }

  if (isPortable || downloadedFile.path.toLowerCase().endsWith('.zip')) {
    await _launchPortableZipUpdater(downloadedFile);
  } else {
    await _launchInnoInstaller(downloadedFile);
  }

  await exitApp();
}

String _escapePsSingleQuoted(String value) => value.replaceAll("'", "''");

Future<void> _launchInnoInstaller(File installerFile) async {
  final escapedPath = _escapePsSingleQuoted(installerFile.path);
  const args = [
    '/SILENT',
    '/SUPPRESSMSGBOXES',
    '/NORESTART',
    '/SP-',
    '/CLOSEAPPLICATIONS',
    '/FORCECLOSEAPPLICATIONS',
    '/LAUNCHAFTERUPDATE=1',
  ];
  final psArgs = args.map((arg) => "'$arg'").join(', ');
  final command = "Start-Sleep -Milliseconds 700; Start-Process -FilePath '$escapedPath' -ArgumentList @($psArgs)";

  _logger.info('Launching Windows installer: ${installerFile.path}');
  await Process.start(
    'powershell.exe',
    [
      '-NoProfile',
      '-NonInteractive',
      '-WindowStyle',
      'Hidden',
      '-Command',
      command,
    ],
    mode: ProcessStartMode.detached,
  );
}

Future<void> _launchPortableZipUpdater(File zipFile) async {
  final executablePath = Platform.resolvedExecutable;
  final appDir = p.dirname(executablePath);
  final tempDir = zipFile.parent.path;
  final scriptFile = File(p.join(tempDir, 'apply_portable_update.ps1'));
  final stagingDir = p.join(tempDir, 'staging_${DateTime.now().millisecondsSinceEpoch}');

  final escapedZip = _escapePsSingleQuoted(zipFile.path);
  final escapedStaging = _escapePsSingleQuoted(stagingDir);
  final escapedAppDir = _escapePsSingleQuoted(appDir);
  final escapedExe = _escapePsSingleQuoted(executablePath);

  final scriptContent =
      '''
\$ErrorActionPreference = 'Stop'
\$parentPid = $pid
for (\$i = 0; \$i -lt 60; \$i++) {
  if (-not (Get-Process -Id \$parentPid -ErrorAction SilentlyContinue)) { break }
  Start-Sleep -Milliseconds 500
}
if (Test-Path -LiteralPath '$escapedStaging') {
  Remove-Item -LiteralPath '$escapedStaging' -Recurse -Force
}
Expand-Archive -LiteralPath '$escapedZip' -DestinationPath '$escapedStaging' -Force
\$stagedSettings = Join-Path '$escapedStaging' 'settings.json'
if (Test-Path -LiteralPath \$stagedSettings) {
  Remove-Item -LiteralPath \$stagedSettings -Force
}
Copy-Item -Path (Join-Path '$escapedStaging' '*') -Destination '$escapedAppDir' -Recurse -Force
Start-Process -FilePath '$escapedExe'
Remove-Item -LiteralPath '$escapedStaging' -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath '$escapedZip' -Force -ErrorAction SilentlyContinue
''';

  await scriptFile.writeAsString(scriptContent);
  _logger.info('Launching Windows portable updater script: ${scriptFile.path}');
  await Process.start(
    'powershell.exe',
    [
      '-NoProfile',
      '-NonInteractive',
      '-WindowStyle',
      'Hidden',
      '-ExecutionPolicy',
      'Bypass',
      '-File',
      scriptFile.path,
    ],
    mode: ProcessStartMode.detached,
  );
}
