import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:logging/logging.dart';
import 'package:win32_registry/win32_registry.dart';

final _logger = Logger('WindowsTlsHelper');

// Win32 CryptoAPI constants (wincrypt.h)
const _x509AsnEncoding = 0x00000001;
const _pkcs7AsnEncoding = 0x00010000;
const _certStoreProvSystemA = 9;
const _certStoreOpenExistingFlag = 0x00004000;
const _certStoreReadonlyFlag = 0x00008000;
const _certSystemStoreCurrentUser = 0x00010000;
const _certSystemStoreLocalMachine = 0x00020000;
const _certChainPolicySsl = 4;
const _authTypeServer = 2;
const _usageMatchTypeAnd = 0;
const _oidPkixKpServerAuth = '1.3.6.1.5.5.7.3.1';
const _lptr = 0x0040; // LMEM_FIXED | LMEM_ZEROINIT

final class _CertContext extends Struct {
  @Uint32()
  external int dwCertEncodingType;

  external Pointer<Uint8> pbCertEncoded;

  @Uint32()
  external int cbCertEncoded;

  external Pointer<Void> pCertInfo;

  external Pointer<Void> hCertStore;
}

final class _CtlUsage extends Struct {
  @Uint32()
  external int cUsageIdentifier;

  external Pointer<Pointer<Uint8>> rgpszUsageIdentifier;
}

final class _CertUsageMatch extends Struct {
  @Uint32()
  external int dwType;

  external _CtlUsage usage;
}

final class _CertChainPara extends Struct {
  @Uint32()
  external int cbSize;

  external _CertUsageMatch requestedUsage;
}

final class _SslExtraCertChainPolicyPara extends Struct {
  @Uint32()
  external int cbSize;

  @Uint32()
  external int dwAuthType;

  @Uint32()
  external int fdwChecks;

  external Pointer<Uint16> pwszServerName;
}

final class _CertChainPolicyPara extends Struct {
  @Uint32()
  external int cbSize;

  @Uint32()
  external int dwFlags;

  external Pointer<Void> pvExtraPolicyPara;
}

final class _CertChainPolicyStatus extends Struct {
  @Uint32()
  external int cbSize;

  @Uint32()
  external int dwError;

  @Int32()
  external int lChainIndex;

  @Int32()
  external int lElementIndex;

  external Pointer<Void> pvExtraPolicyStatus;
}

typedef _LocalAllocNative = Pointer<Void> Function(Uint32, IntPtr);
typedef _LocalAllocDart = Pointer<Void> Function(int, int);

typedef _LocalFreeNative = Pointer<Void> Function(Pointer<Void>);
typedef _LocalFreeDart = Pointer<Void> Function(Pointer<Void>);

typedef _CertOpenStoreNative = Pointer<Void> Function(Pointer<Void>, Uint32, IntPtr, Uint32, Pointer<Void>);
typedef _CertOpenStoreDart = Pointer<Void> Function(Pointer<Void>, int, int, int, Pointer<Void>);

typedef _CertEnumNative = Pointer<_CertContext> Function(Pointer<Void>, Pointer<_CertContext>);
typedef _CertEnumDart = Pointer<_CertContext> Function(Pointer<Void>, Pointer<_CertContext>);

typedef _CertCloseStoreNative = Int32 Function(Pointer<Void>, Uint32);
typedef _CertCloseStoreDart = int Function(Pointer<Void>, int);

typedef _CertCreateCtxNative = Pointer<_CertContext> Function(Uint32, Pointer<Uint8>, Uint32);
typedef _CertCreateCtxDart = Pointer<_CertContext> Function(int, Pointer<Uint8>, int);

typedef _CertFreeCtxNative = Int32 Function(Pointer<_CertContext>);
typedef _CertFreeCtxDart = int Function(Pointer<_CertContext>);

typedef _CertGetChainNative =
    Int32 Function(
      Pointer<Void>,
      Pointer<_CertContext>,
      Pointer<Void>,
      Pointer<Void>,
      Pointer<_CertChainPara>,
      Uint32,
      Pointer<Void>,
      Pointer<Pointer<Void>>,
    );
typedef _CertGetChainDart =
    int Function(
      Pointer<Void>,
      Pointer<_CertContext>,
      Pointer<Void>,
      Pointer<Void>,
      Pointer<_CertChainPara>,
      int,
      Pointer<Void>,
      Pointer<Pointer<Void>>,
    );

typedef _CertVerifyPolicyNative =
    Int32 Function(
      Pointer<Void>,
      Pointer<Void>,
      Pointer<_CertChainPolicyPara>,
      Pointer<_CertChainPolicyStatus>,
    );
typedef _CertVerifyPolicyDart =
    int Function(
      Pointer<Void>,
      Pointer<Void>,
      Pointer<_CertChainPolicyPara>,
      Pointer<_CertChainPolicyStatus>,
    );

typedef _CertFreeChainNative = Void Function(Pointer<Void>);
typedef _CertFreeChainDart = void Function(Pointer<Void>);

class _WinCryptoBindings {
  final _LocalAllocDart localAlloc;
  final _LocalFreeDart localFree;
  final _CertOpenStoreDart certOpenStore;
  final _CertEnumDart certEnumCertificatesInStore;
  final _CertCloseStoreDart certCloseStore;
  final _CertCreateCtxDart certCreateCertificateContext;
  final _CertFreeCtxDart certFreeCertificateContext;
  final _CertGetChainDart certGetCertificateChain;
  final _CertVerifyPolicyDart certVerifyCertificateChainPolicy;
  final _CertFreeChainDart certFreeCertificateChain;

  _WinCryptoBindings._({
    required this.localAlloc,
    required this.localFree,
    required this.certOpenStore,
    required this.certEnumCertificatesInStore,
    required this.certCloseStore,
    required this.certCreateCertificateContext,
    required this.certFreeCertificateContext,
    required this.certGetCertificateChain,
    required this.certVerifyCertificateChainPolicy,
    required this.certFreeCertificateChain,
  });

  static _WinCryptoBindings? _instance;

  static _WinCryptoBindings? load() {
    if (!Platform.isWindows) {
      return null;
    }
    if (_instance != null) {
      return _instance;
    }
    try {
      final kernel32 = DynamicLibrary.open('kernel32.dll');
      final crypt32 = DynamicLibrary.open('crypt32.dll');
      _instance = _WinCryptoBindings._(
        localAlloc: kernel32.lookupFunction<_LocalAllocNative, _LocalAllocDart>('LocalAlloc'),
        localFree: kernel32.lookupFunction<_LocalFreeNative, _LocalFreeDart>('LocalFree'),
        certOpenStore: crypt32.lookupFunction<_CertOpenStoreNative, _CertOpenStoreDart>('CertOpenStore'),
        certEnumCertificatesInStore: crypt32.lookupFunction<_CertEnumNative, _CertEnumDart>('CertEnumCertificatesInStore'),
        certCloseStore: crypt32.lookupFunction<_CertCloseStoreNative, _CertCloseStoreDart>('CertCloseStore'),
        certCreateCertificateContext: crypt32.lookupFunction<_CertCreateCtxNative, _CertCreateCtxDart>('CertCreateCertificateContext'),
        certFreeCertificateContext: crypt32.lookupFunction<_CertFreeCtxNative, _CertFreeCtxDart>('CertFreeCertificateContext'),
        certGetCertificateChain: crypt32.lookupFunction<_CertGetChainNative, _CertGetChainDart>('CertGetCertificateChain'),
        certVerifyCertificateChainPolicy: crypt32.lookupFunction<_CertVerifyPolicyNative, _CertVerifyPolicyDart>('CertVerifyCertificateChainPolicy'),
        certFreeCertificateChain: crypt32.lookupFunction<_CertFreeChainNative, _CertFreeChainDart>('CertFreeCertificateChain'),
      );
      return _instance;
    } catch (e) {
      _logger.warning('Failed to load Windows CryptoAPI bindings: $e');
      return null;
    }
  }

  Pointer<Uint8> allocAnsiString(String value) {
    final encoded = ascii.encode(value);
    final ptr = localAlloc(_lptr, encoded.length + 1).cast<Uint8>();
    if (ptr == nullptr) {
      throw StateError('LocalAlloc failed for ANSI string');
    }
    final list = ptr.asTypedList(encoded.length + 1);
    list.setAll(0, encoded);
    list[encoded.length] = 0;
    return ptr;
  }

  Pointer<Uint16> allocUtf16String(String value) {
    final units = value.codeUnits;
    final ptr = localAlloc(_lptr, (units.length + 1) * 2).cast<Uint16>();
    if (ptr == nullptr) {
      throw StateError('LocalAlloc failed for UTF-16 string');
    }
    final list = ptr.asTypedList(units.length + 1);
    list.setAll(0, units);
    list[units.length] = 0;
    return ptr;
  }

  Pointer<Uint8> allocBytes(Uint8List bytes) {
    final ptr = localAlloc(_lptr, bytes.length).cast<Uint8>();
    if (ptr == nullptr) {
      throw StateError('LocalAlloc failed for byte buffer');
    }
    ptr.asTypedList(bytes.length).setAll(0, bytes);
    return ptr;
  }
}

SecurityContext? _cachedWindowsSecurityContext;

/// Creates an [HttpClient] that trusts both Dart's default roots and the Windows
/// OS Certificate Store (including Windows AuthRoot/AIA chain validation and
/// Windows system proxy settings).
HttpClient createUpdaterHttpClient() {
  if (!Platform.isWindows) {
    return HttpClient();
  }

  final context = _getOrCreateWindowsSecurityContext();
  final client = context != null ? HttpClient(context: context) : HttpClient();
  client.badCertificateCallback = (X509Certificate cert, String host, int port) {
    return verifyWindowsServerCertificate(cert.der, host);
  };
  client.findProxy = _findWindowsProxy;
  return client;
}

/// Loads certificates from Windows `ROOT` and `CA` stores (both CurrentUser and LocalMachine)
/// into a cached [SecurityContext] with Dart's built-in trusted roots preserved.
SecurityContext? _getOrCreateWindowsSecurityContext() {
  if (_cachedWindowsSecurityContext != null) {
    return _cachedWindowsSecurityContext;
  }

  final context = SecurityContext(withTrustedRoots: true);
  final loadedCount = loadWindowsCertificatesIntoContext(context);
  _logger.info('Loaded $loadedCount certificates from Windows Certificate Store.');
  _cachedWindowsSecurityContext = context;
  return context;
}

/// Loads X.509 certificates from Windows `ROOT` and `CA` stores into [context].
/// Returns the number of certificates successfully added.
int loadWindowsCertificatesIntoContext(SecurityContext context) {
  final bindings = _WinCryptoBindings.load();
  if (bindings == null) {
    return 0;
  }

  const storeTargets = [
    ('ROOT', _certSystemStoreLocalMachine),
    ('ROOT', _certSystemStoreCurrentUser),
    ('CA', _certSystemStoreLocalMachine),
    ('CA', _certSystemStoreCurrentUser),
  ];

  final seenBase64 = <String>{};
  var loadedCount = 0;

  for (final (storeName, locationFlag) in storeTargets) {
    final storeNamePtr = bindings.allocAnsiString(storeName);
    Pointer<Void> hStore = nullptr;
    try {
      hStore = bindings.certOpenStore(
        Pointer<Void>.fromAddress(_certStoreProvSystemA),
        0,
        0,
        locationFlag | _certStoreOpenExistingFlag | _certStoreReadonlyFlag,
        storeNamePtr.cast<Void>(),
      );
      if (hStore == nullptr) {
        continue;
      }

      Pointer<_CertContext> pCert = nullptr;
      while (true) {
        pCert = bindings.certEnumCertificatesInStore(hStore, pCert);
        if (pCert == nullptr) {
          break;
        }
        final certRef = pCert.ref;
        if ((certRef.dwCertEncodingType & _x509AsnEncoding) == 0 || certRef.cbCertEncoded <= 0 || certRef.pbCertEncoded == nullptr) {
          continue;
        }

        final derBytes = certRef.pbCertEncoded.asTypedList(certRef.cbCertEncoded);
        final encoded = base64.encode(derBytes);
        if (!seenBase64.add(encoded)) {
          continue;
        }

        try {
          final pem = _derBase64ToPem(encoded);
          context.setTrustedCertificatesBytes(ascii.encode(pem));
          loadedCount++;
        } catch (_) {
          // Skip certificates unsupported by BoringSSL (e.g. legacy algorithms).
        }
      }
    } catch (e) {
      _logger.fine('Reading Windows certificate store $storeName failed: $e');
    } finally {
      if (hStore != nullptr) {
        bindings.certCloseStore(hStore, 0);
      }
      bindings.localFree(storeNamePtr.cast<Void>());
    }
  }

  return loadedCount;
}

String _derBase64ToPem(String b64) {
  final buffer = StringBuffer('-----BEGIN CERTIFICATE-----\n');
  for (var i = 0; i < b64.length; i += 64) {
    final end = (i + 64 < b64.length) ? i + 64 : b64.length;
    buffer.writeln(b64.substring(i, end));
  }
  buffer.write('-----END CERTIFICATE-----\n');
  return buffer.toString();
}

/// Validates a server leaf certificate against the Windows CryptoAPI SSL chain policy
/// (including Windows AuthRoot updates, AIA intermediate fetching, and hostname matching).
bool verifyWindowsServerCertificate(Uint8List certDer, String host) {
  if (!Platform.isWindows || certDer.isEmpty || host.trim().isEmpty) {
    return false;
  }

  final bindings = _WinCryptoBindings.load();
  if (bindings == null) {
    return false;
  }

  Pointer<Uint8> certBytesPtr = nullptr;
  Pointer<_CertContext> certContextPtr = nullptr;
  Pointer<Uint8> oidPtr = nullptr;
  Pointer<Pointer<Uint8>> oidArrayPtr = nullptr;
  Pointer<_CertChainPara> chainParaPtr = nullptr;
  Pointer<Pointer<Void>> chainContextOutPtr = nullptr;
  Pointer<Void> chainContextPtr = nullptr;
  Pointer<Uint16> hostPtr = nullptr;
  Pointer<_SslExtraCertChainPolicyPara> sslParaPtr = nullptr;
  Pointer<_CertChainPolicyPara> policyParaPtr = nullptr;
  Pointer<_CertChainPolicyStatus> policyStatusPtr = nullptr;

  try {
    certBytesPtr = bindings.allocBytes(certDer);
    certContextPtr = bindings.certCreateCertificateContext(
      _x509AsnEncoding | _pkcs7AsnEncoding,
      certBytesPtr,
      certDer.length,
    );
    if (certContextPtr == nullptr) {
      return false;
    }

    oidPtr = bindings.allocAnsiString(_oidPkixKpServerAuth);
    oidArrayPtr = bindings.localAlloc(_lptr, sizeOf<Pointer<Uint8>>()).cast<Pointer<Uint8>>();
    oidArrayPtr.value = oidPtr;

    chainParaPtr = bindings.localAlloc(_lptr, sizeOf<_CertChainPara>()).cast<_CertChainPara>();
    chainParaPtr.ref.cbSize = sizeOf<_CertChainPara>();
    chainParaPtr.ref.requestedUsage.dwType = _usageMatchTypeAnd;
    chainParaPtr.ref.requestedUsage.usage.cUsageIdentifier = 1;
    chainParaPtr.ref.requestedUsage.usage.rgpszUsageIdentifier = oidArrayPtr;

    chainContextOutPtr = bindings.localAlloc(_lptr, sizeOf<Pointer<Void>>()).cast<Pointer<Void>>();

    final builtChain = bindings.certGetCertificateChain(
      nullptr,
      certContextPtr,
      nullptr,
      nullptr,
      chainParaPtr,
      0,
      nullptr,
      chainContextOutPtr,
    );
    chainContextPtr = chainContextOutPtr.value;
    if (builtChain == 0 || chainContextPtr == nullptr) {
      return false;
    }

    hostPtr = bindings.allocUtf16String(host);

    sslParaPtr = bindings.localAlloc(_lptr, sizeOf<_SslExtraCertChainPolicyPara>()).cast<_SslExtraCertChainPolicyPara>();
    sslParaPtr.ref.cbSize = sizeOf<_SslExtraCertChainPolicyPara>();
    sslParaPtr.ref.dwAuthType = _authTypeServer;
    sslParaPtr.ref.fdwChecks = 0;
    sslParaPtr.ref.pwszServerName = hostPtr;

    policyParaPtr = bindings.localAlloc(_lptr, sizeOf<_CertChainPolicyPara>()).cast<_CertChainPolicyPara>();
    policyParaPtr.ref.cbSize = sizeOf<_CertChainPolicyPara>();
    policyParaPtr.ref.dwFlags = 0;
    policyParaPtr.ref.pvExtraPolicyPara = sslParaPtr.cast<Void>();

    policyStatusPtr = bindings.localAlloc(_lptr, sizeOf<_CertChainPolicyStatus>()).cast<_CertChainPolicyStatus>();
    policyStatusPtr.ref.cbSize = sizeOf<_CertChainPolicyStatus>();

    final verified = bindings.certVerifyCertificateChainPolicy(
      Pointer<Void>.fromAddress(_certChainPolicySsl),
      chainContextPtr,
      policyParaPtr,
      policyStatusPtr,
    );

    if (verified == 0) {
      return false;
    }
    final dwError = policyStatusPtr.ref.dwError;
    if (dwError != 0) {
      _logger.warning('Windows SSL certificate policy rejected $host (dwError=0x${dwError.toRadixString(16)})');
      return false;
    }
    return true;
  } catch (e) {
    _logger.warning('Windows CryptoAPI certificate verification failed for $host: $e');
    return false;
  } finally {
    if (chainContextPtr != nullptr) {
      bindings.certFreeCertificateChain(chainContextPtr);
    }
    if (certContextPtr != nullptr) {
      bindings.certFreeCertificateContext(certContextPtr);
    }
    for (final ptr in [
      policyStatusPtr.cast<Void>(),
      policyParaPtr.cast<Void>(),
      sslParaPtr.cast<Void>(),
      hostPtr.cast<Void>(),
      chainContextOutPtr.cast<Void>(),
      chainParaPtr.cast<Void>(),
      oidArrayPtr.cast<Void>(),
      oidPtr.cast<Void>(),
      certBytesPtr.cast<Void>(),
    ]) {
      if (ptr != nullptr) {
        bindings.localFree(ptr);
      }
    }
  }
}

/// Parses a Windows `ProxyServer` registry value (`host:port` or `http=...;https=...`)
/// into a Dart [HttpClient.findProxy] directive.
String resolveWindowsProxyDirective({
  required Uri uri,
  required String? proxyServer,
  String? proxyOverride,
}) {
  final rawServer = proxyServer?.trim() ?? '';
  if (rawServer.isEmpty) {
    return 'DIRECT';
  }

  final hostLower = uri.host.toLowerCase();
  if (hostLower == 'localhost' || hostLower == '127.0.0.1' || hostLower == '::1') {
    return 'DIRECT';
  }

  if (proxyOverride != null && proxyOverride.trim().isNotEmpty) {
    for (final entry in proxyOverride.split(';')) {
      final pattern = entry.trim().toLowerCase();
      if (pattern.isEmpty) {
        continue;
      }
      if (pattern == '<local>' && !hostLower.contains('.')) {
        return 'DIRECT';
      }
      final regex = RegExp('^${RegExp.escape(pattern).replaceAll(r'\*', '.*')}\$');
      if (regex.hasMatch(hostLower)) {
        return 'DIRECT';
      }
    }
  }

  String? selected;
  if (rawServer.contains('=')) {
    final map = <String, String>{};
    for (final part in rawServer.split(';')) {
      final idx = part.indexOf('=');
      if (idx > 0) {
        final key = part.substring(0, idx).trim().toLowerCase();
        final value = part.substring(idx + 1).trim();
        if (value.isNotEmpty) {
          map[key] = value;
        }
      }
    }
    selected = map[uri.scheme.toLowerCase()] ?? map['https'] ?? map['http'];
  } else {
    selected = rawServer;
  }

  if (selected == null || selected.isEmpty) {
    return 'DIRECT';
  }

  final cleaned = selected.replaceFirst(RegExp(r'^https?://', caseSensitive: false), '');
  if (cleaned.isEmpty) {
    return 'DIRECT';
  }
  return 'PROXY $cleaned; DIRECT';
}

String _findWindowsProxy(Uri uri) {
  final envProxy = HttpClient.findProxyFromEnvironment(uri);
  if (envProxy != 'DIRECT') {
    return envProxy;
  }

  try {
    final key = Registry.openPath(
      RegistryHive.currentUser,
      path: r'Software\Microsoft\Windows\CurrentVersion\Internet Settings',
      desiredAccessRights: AccessRights.readOnly,
    );
    try {
      final enabled = key.getIntValue('ProxyEnable') ?? 0;
      if (enabled != 1) {
        return 'DIRECT';
      }
      final proxyServer = key.getStringValue('ProxyServer');
      final proxyOverride = key.getStringValue('ProxyOverride');
      return resolveWindowsProxyDirective(
        uri: uri,
        proxyServer: proxyServer,
        proxyOverride: proxyOverride,
      );
    } finally {
      key.close();
    }
  } catch (e) {
    _logger.fine('Reading Windows proxy settings failed: $e');
    return 'DIRECT';
  }
}
