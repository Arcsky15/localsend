import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:localsend_app/model/update_info.dart';
import 'package:localsend_app/util/native/app_updater.dart';
import 'package:test/test.dart';

void main() {
  group('normalizeGitHubRepository', () {
    test('accepts owner/repo and GitHub URLs', () {
      expect(normalizeGitHubRepository('localsend/localsend'), 'localsend/localsend');
      expect(normalizeGitHubRepository('  Arcsky15/localsend/  '), 'Arcsky15/localsend');
      expect(normalizeGitHubRepository('https://github.com/localsend/localsend'), 'localsend/localsend');
      expect(normalizeGitHubRepository('https://github.com/localsend/localsend.git'), 'localsend/localsend');
      expect(normalizeGitHubRepository('https://github.com/localsend/localsend/releases/latest'), 'localsend/localsend');
      expect(normalizeGitHubRepository('github.com/owner_1/repo-2.test'), 'owner_1/repo-2.test');
    });

    test('rejects invalid inputs', () {
      expect(normalizeGitHubRepository(''), isNull);
      expect(normalizeGitHubRepository('localsend'), isNull);
      expect(normalizeGitHubRepository('https://gitlab.com/localsend/localsend'), isNull);
      expect(normalizeGitHubRepository('owner/repo/extra'), isNull);
      expect(normalizeGitHubRepository('owner/repo?foo=bar'), isNull);
    });
  });

  group('isNewerReleaseVersion', () {
    test('compares semver tags accurately', () {
      expect(isNewerReleaseVersion('v1.20.0', '1.19.0'), isTrue);
      expect(isNewerReleaseVersion('1.19.1', '1.19.0+65'), isTrue);
      expect(isNewerReleaseVersion('v1.19.0', '1.19.0'), isFalse);
      expect(isNewerReleaseVersion('1.18.9', '1.19.0'), isFalse);
      expect(isNewerReleaseVersion('1.19.0', '1.19.0-beta.1'), isTrue);
      expect(isNewerReleaseVersion('1.19.0-beta.1', '1.19.0'), isFalse);
      expect(isNewerReleaseVersion('1.19.0-beta.2', '1.19.0-beta.1'), isTrue);
      expect(isNewerReleaseVersion('invalid', '1.19.0'), isFalse);
    });
  });

  group('parseSha256Sums', () {
    test('parses standard checksum lines', () {
      const hashA = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
      const hashB = 'BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB';
      final parsed = parseSha256Sums('''
# comment
$hashA  LocalSend-1.20.0-windows-x86-64.exe
$hashB *LocalSend-1.20.0-windows-x86-64.zip
not-a-valid-line
''');
      expect(parsed['localsend-1.20.0-windows-x86-64.exe'], hashA);
      expect(parsed['localsend-1.20.0-windows-x86-64.zip'], hashB.toLowerCase());
    });
  });

  group('selectWindowsAsset', () {
    final release = parseGitHubReleaseJson({
      'tag_name': 'v1.20.0',
      'name': 'v1.20.0',
      'body': 'Release notes',
      'html_url': 'https://github.com/Arcsky15/localsend/releases/tag/v1.20.0',
      'published_at': '2026-12-09T00:00:00Z',
      'prerelease': false,
      'assets': [
        {
          'name': 'LocalSend-CLI-1.20.0-windows-x86-64.exe',
          'browser_download_url': 'https://example.com/cli.exe',
          'size': 5000,
        },
        {
          'name': 'LocalSend-1.20.0-windows-x86-64.exe',
          'browser_download_url': 'https://example.com/installer.exe',
          'size': 20000000,
          'digest': 'sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
        },
        {
          'name': 'LocalSend-1.20.0-windows-x86-64.zip',
          'browser_download_url': 'https://example.com/portable-x64.zip',
          'size': 18000000,
        },
        {
          'name': 'LocalSend-1.20.0-windows-arm-64.zip',
          'browser_download_url': 'https://example.com/portable-arm64.zip',
          'size': 17000000,
        },
      ],
    });

    test('selects desktop installer and excludes CLI exe', () {
      final asset = selectWindowsAsset(release, isPortable: false, isArm64: false);
      expect(asset?.name, 'LocalSend-1.20.0-windows-x86-64.exe');
      expect(asset?.sha256, '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef');
    });

    test('selects portable zip matching architecture', () {
      final x64Zip = selectWindowsAsset(release, isPortable: true, isArm64: false);
      final arm64Zip = selectWindowsAsset(release, isPortable: true, isArm64: true);
      expect(x64Zip?.name, 'LocalSend-1.20.0-windows-x86-64.zip');
      expect(arm64Zip?.name, 'LocalSend-1.20.0-windows-arm-64.zip');
    });
  });

  group('HTTP fetch & download', () {
    late HttpServer server;
    late Directory tempDir;

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      tempDir = await Directory.systemTemp.createTemp('localsend_updater_test_');
    });

    tearDown(() async {
      await server.close(force: true);
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('fetches latest release, merges SHA256SUMS.txt, and verifies downloaded asset', () async {
      final payloadBytes = utf8.encode('fake-installer-binary-content');
      final payloadHash = sha256.convert(payloadBytes).toString();
      final baseUrl = 'http://127.0.0.1:${server.port}';

      server.listen((request) async {
        if (request.uri.path == '/repos/Arcsky15/localsend/releases/latest') {
          request.response.headers.contentType = ContentType.json;
          request.response.write(
            jsonEncode({
              'tag_name': 'v1.20.0',
              'name': 'LocalSend 1.20.0',
              'body': 'Auto-update test release',
              'html_url': 'https://github.com/Arcsky15/localsend/releases/tag/v1.20.0',
              'published_at': '2026-12-09T12:00:00Z',
              'prerelease': false,
              'assets': [
                {
                  'name': 'LocalSend-1.20.0-windows-x86-64.exe',
                  'browser_download_url': '$baseUrl/downloads/LocalSend-1.20.0-windows-x86-64.exe',
                  'size': payloadBytes.length,
                },
                {
                  'name': 'SHA256SUMS.txt',
                  'browser_download_url': '$baseUrl/downloads/SHA256SUMS.txt',
                  'size': 120,
                },
              ],
            }),
          );
        } else if (request.uri.path == '/downloads/SHA256SUMS.txt') {
          request.response.write('$payloadHash  LocalSend-1.20.0-windows-x86-64.exe\n');
        } else if (request.uri.path == '/downloads/LocalSend-1.20.0-windows-x86-64.exe') {
          request.response.contentLength = payloadBytes.length;
          request.response.add(payloadBytes);
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });

      final release = await fetchLatestGitHubRelease(
        repository: 'Arcsky15/localsend',
        apiBaseUrl: baseUrl,
      );
      expect(release.version, '1.20.0');

      final asset = selectWindowsAsset(release, isPortable: false, isArm64: false);
      expect(asset, isNotNull);
      expect(asset!.sha256, payloadHash);

      var lastReceived = 0;
      final file = await downloadUpdateAsset(
        asset: asset,
        targetDir: tempDir,
        onProgress: (received, _) => lastReceived = received,
      );
      expect(file.existsSync(), isTrue);
      expect(lastReceived, payloadBytes.length);
      expect(await file.readAsBytes(), payloadBytes);

      final badAsset = AppUpdateAsset(
        name: asset.name,
        downloadUrl: asset.downloadUrl,
        size: asset.size,
        sha256: '0000000000000000000000000000000000000000000000000000000000000000',
      );
      await expectLater(
        () => downloadUpdateAsset(asset: badAsset, targetDir: tempDir),
        throwsA(isA<UpdateException>()),
      );
    });
  });
}
