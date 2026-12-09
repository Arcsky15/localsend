import 'dart:io';
import 'dart:typed_data';

import 'package:localsend_app/util/native/windows_tls_helper.dart';
import 'package:test/test.dart';

void main() {
  group('resolveWindowsProxyDirective', () {
    final httpsUri = Uri.parse('https://api.github.com/repos/Arcsky15/localsend/releases/latest');
    final localUri = Uri.parse('http://127.0.0.1:8080/test');

    test('returns DIRECT when proxy is empty or localhost', () {
      expect(resolveWindowsProxyDirective(uri: httpsUri, proxyServer: null), 'DIRECT');
      expect(resolveWindowsProxyDirective(uri: httpsUri, proxyServer: '   '), 'DIRECT');
      expect(resolveWindowsProxyDirective(uri: localUri, proxyServer: '127.0.0.1:7890'), 'DIRECT');
    });

    test('supports simple host:port and scheme-mapped proxy strings', () {
      expect(
        resolveWindowsProxyDirective(uri: httpsUri, proxyServer: '127.0.0.1:7890'),
        'PROXY 127.0.0.1:7890; DIRECT',
      );
      expect(
        resolveWindowsProxyDirective(uri: httpsUri, proxyServer: 'http=10.0.0.1:8080;https=10.0.0.2:8443'),
        'PROXY 10.0.0.2:8443; DIRECT',
      );
      expect(
        resolveWindowsProxyDirective(uri: httpsUri, proxyServer: 'https://proxy.local:3128'),
        'PROXY proxy.local:3128; DIRECT',
      );
    });

    test('respects ProxyOverride bypass patterns', () {
      expect(
        resolveWindowsProxyDirective(
          uri: httpsUri,
          proxyServer: '127.0.0.1:7890',
          proxyOverride: 'localhost;*.github.com;<local>',
        ),
        'DIRECT',
      );
      expect(
        resolveWindowsProxyDirective(
          uri: Uri.parse('https://intranet/api'),
          proxyServer: '127.0.0.1:7890',
          proxyOverride: '<local>',
        ),
        'DIRECT',
      );
    });
  });

  group('Windows CryptoAPI TLS', () {
    test('loads Windows Certificate Store and validates server certificates', () async {
      if (!Platform.isWindows) {
        expect(verifyWindowsServerCertificate(Uint8List(0), 'api.github.com'), isFalse);
        return;
      }

      final context = SecurityContext(withTrustedRoots: true);
      final count = loadWindowsCertificatesIntoContext(context);
      expect(count, greaterThan(0));

      // Invalid DER bytes must always be rejected.
      expect(verifyWindowsServerCertificate(Uint8List.fromList([1, 2, 3, 4]), 'api.github.com'), isFalse);

      // Verify real TLS handshake and Windows CryptoAPI SSL chain + hostname validation.
      final socket = await SecureSocket.connect(
        'api.github.com',
        443,
        context: context,
        timeout: const Duration(seconds: 15),
      );
      try {
        final peerCert = socket.peerCertificate;
        expect(peerCert, isNotNull);
        expect(verifyWindowsServerCertificate(peerCert!.der, 'api.github.com'), isTrue);
        expect(verifyWindowsServerCertificate(peerCert.der, 'wrong-host.invalid'), isFalse);
      } finally {
        await socket.close();
      }
    });
  });
}
