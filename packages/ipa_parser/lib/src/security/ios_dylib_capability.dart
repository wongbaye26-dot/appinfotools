import 'dart:convert';
import 'dart:typed_data';

import 'package:analysis_model/analysis_model.dart';

import '../macho.dart';
import 'ios_crypto_audit.dart';

/// 一个内嵌动态库的**能力画像**。
///
/// 为什么单独做这一层：`IosPrivacyAudit` 原本把所有可执行文件串起来扫，
/// 命中只记「哪个文件出现过这个字面量」（`IosCryptoSignals.sources`）。
/// 注入型动态库需要的不是「全包里出现过 UIPasteboard」，而是
/// 「**这个 dylib 自己**能不能读剪贴板、能不能联网、有没有写死的收款地址」。
/// 只有按文件聚合，才能回答「它能不能盗 U」，而不是「这个包里有这些东西」。
class IosDylibProfile {
  final String path;
  final int sizeBytes;

  /// 命中的能力集合。
  final Set<IosDylibCapability> capabilities;

  /// 能力 → 命中的原始字符串样本（最多 3 条，供证据展示）。
  final Map<IosDylibCapability, List<String>> samples;

  /// 写死的链上地址（公共信息，不脱敏）。
  final List<CryptoAddressHit> addresses;

  /// 动态库自己声明的依赖（`LC_LOAD_DYLIB`），含 `@executable_path/...`。
  final List<String> linkedLibraries;

  /// 未定义符号数量（导入的 API 总数）。
  final int importedSymbols;

  /// 从字符串里抽出的 URL 主机名（最多 12 个，去重）。
  final List<String> domains;

  /// `LC_ID_DYLIB` 安装名。磁盘文件名与安装名不一致，是「换名后再签」
  /// 的典型痕迹（实测样本文件名 `qbkstregiv.dylib`，安装名却是
  /// `@executable_path/libDylibCount.dylib`）。
  final String? installName;

  /// 是否成功按 Mach-O 解析。为 false 时上面两个字段为空，能力判断
  /// 仍基于字符串——字符串扫描不依赖格式解析。
  final bool isMachO;

  const IosDylibProfile({
    required this.path,
    required this.sizeBytes,
    required this.capabilities,
    required this.samples,
    required this.addresses,
    this.linkedLibraries = const [],
    this.importedSymbols = 0,
    this.domains = const [],
    this.installName,
    this.isMachO = false,
  });

  bool get isEmpty => capabilities.isEmpty;

  /// 是否具备「拿到钱」的前半段：钱包 SDK / 助记词 / 写死地址。
  bool get hasWalletPrimitive =>
      capabilities.contains(IosDylibCapability.walletSdk) ||
      capabilities.contains(IosDylibCapability.keyMaterial) ||
      addresses.isNotEmpty;

  /// 是否具备外带通道：剪贴板、网络、WebView 注入、截屏。
  bool get hasChannel =>
      capabilities.contains(IosDylibCapability.pasteboard) ||
      capabilities.contains(IosDylibCapability.network) ||
      capabilities.contains(IosDylibCapability.webviewInjection) ||
      capabilities.contains(IosDylibCapability.screenCapture);
}

/// 动态库里与「越权 / 盗 U」相关的静态能力。
enum IosDylibCapability {
  walletSdk('wallet-sdk'),
  keyMaterial('key-material'),
  pasteboard('pasteboard'),
  onChainAddress('on-chain-address'),
  network('network'),
  keychain('keychain'),
  biometrics('biometrics'),
  screenCapture('screen-capture'),
  webviewInjection('webview-injection'),
  hooking('hooking'),
  cryptoPrimitives('crypto-primitives'),
  deviceFingerprint('device-fingerprint'),
  proxyDetection('proxy-detection');

  final String label;

  const IosDylibCapability(this.label);
}

/// 只做**能力**判断，不做行为判断。
///
/// 每个能力表都是「出现即说明代码里有这条路径」，不是「已经被用来偷」。
/// 证据里保留命中的原始符号，让人和模型自己复核，而不是让规则替它们下结论。
class IosDylibScanner {
  IosDylibScanner._();

  /// 单个动态库最多解出多少字符串（防止异常大文件把扫描拖住）。
  static const int maxBytesScanned = 16 * 1024 * 1024;

  static const int _minStringLength = 6;

  static const int _maxSamplesPerCapability = 3;

  static final Map<IosDylibCapability, List<String>> _literals = {
    // 钱包 SDK 与密钥材料直接复用「盗 U」信号表：两张表分家会漂移。
    IosDylibCapability.walletSdk: [
      for (final marker in walletSdkMarkers)
        iosCryptoMarkers.firstWhere((m) => m.id == marker).literal,
    ],
    IosDylibCapability.keyMaterial: [
      for (final marker in keyMaterialMarkers)
        iosCryptoMarkers.firstWhere((m) => m.id == marker).literal,
    ],
    IosDylibCapability.pasteboard: [
      for (final marker in pasteboardMarkers)
        iosCryptoMarkers.firstWhere((m) => m.id == marker).literal,
    ],
    IosDylibCapability.network: [
      'nsurlsession',
      'nsurlconnection',
      'cfnetwork',
      'nsmutablerequest',
      'socket(',
      'getaddrinfo',
    ],
    IosDylibCapability.keychain: [
      'secitemcopymatching',
      'secitemadd',
      'secitemupdate',
      'ksecclass',
      'ksecattrservice',
    ],
    IosDylibCapability.biometrics: [
      'lacontext',
      'evaluatepolicy',
      'biometrytype',
    ],
    IosDylibCapability.screenCapture: [
      'rpscreenrecorder',
      'drawviewhierarchy',
      'takesnapshot',
      'uiscreen',
    ],
    IosDylibCapability.webviewInjection: [
      'adduserscript',
      'wkuserscript',
      'evaluatejavascript',
      'wkscriptmessagehandler',
    ],
    IosDylibCapability.hooking: [
      'mshookfunction',
      'mshookmessageex',
      'fishhook',
      'method_exchangeimplementations',
      'class_replacemethod',
      'dyld_get_image_header',
    ],
    // 加密原语本身不是坏事；进画像是因为「读密钥 + 加密 + 联网」是外带
    // 链条的常见组合，缺了这一格模型就只能猜。
    IosDylibCapability.cryptoPrimitives: [
      'cccrypt',
      'cc_sha256',
      'cc_md5',
      'cchmac',
      'secrandomcopybytes',
    ],
    IosDylibCapability.deviceFingerprint: [
      'identifierforvendor',
      'sysctlbyname',
      'uname(',
      'iokit',
      'advertisingidentifier',
    ],
    IosDylibCapability.proxyDetection: [
      'cfnetworkcopysystemproxysettings',
      'cfnetworkcopyproxiesforurl',
    ],
  };

  /// 扫描一个 dylib 的原始字节。
  static IosDylibProfile scan({
    required String path,
    required Uint8List bytes,
  }) {
    final capabilities = <IosDylibCapability>{};
    final samples = <IosDylibCapability, List<String>>{};
    final addresses = <CryptoAddressHit>{};

    final macho = MachOParser.parse(bytes);
    final domains = <String>{};
    final limit =
        bytes.length < maxBytesScanned ? bytes.length : maxBytesScanned;
    final lowerLiterals = {
      for (final entry in _literals.entries)
        entry.key: [for (final literal in entry.value) literal.toLowerCase()],
    };

    for (final text in _asciiStrings(bytes, limit)) {
      final lower = text.toLowerCase();
      for (final entry in lowerLiterals.entries) {
        for (final literal in entry.value) {
          if (!lower.contains(literal)) continue;
          capabilities.add(entry.key);
          final bucket = samples.putIfAbsent(entry.key, () => <String>[]);
          if (bucket.length < _maxSamplesPerCapability &&
              !bucket.contains(text)) {
            bucket.add(text);
          }
          break;
        }
      }
      // URL 主机名：只留 http(s) 的 host，路径与查询串丢掉——AI 需要的
      // 是「往哪发」，不是完整请求。
      if (domains.length < 12 &&
          (text.contains('http://') || text.contains('https://'))) {
        for (final match in _urlPattern.allMatches(text)) {
          final host = match.group(1);
          if (host != null && host.isNotEmpty) domains.add(host.toLowerCase());
          if (domains.length >= 12) break;
        }
      }
      // 链上地址最短 34 字符，短串直接跳过地址正则。
      if (text.length >= 34 && addresses.length < 32) {
        for (final hit in findCryptoAddresses(text)) {
          if (addresses.add(hit)) {
            capabilities.add(IosDylibCapability.onChainAddress);
          }
        }
      }
    }

    return IosDylibProfile(
      path: path,
      sizeBytes: bytes.length,
      capabilities: capabilities,
      samples: samples,
      addresses: addresses.toList(growable: false),
      linkedLibraries: macho.isMachO
          ? [for (final image in macho.images) ...image.linkedLibraries]
          : const [],
      importedSymbols: macho.isMachO
          ? macho.images.fold<int>(
              0,
              (sum, image) =>
                  sum +
                  image.symbols.where((symbol) => symbol.isUndefined).length,
            )
          : 0,
      domains: domains.toList(growable: false),
      installName: macho.isMachO && macho.images.isNotEmpty
          ? macho.images.first.installName
          : null,
      isMachO: macho.isMachO,
    );
  }

  /// 把能力画像折成发现项。
  ///
  /// 只对「**同时**有钱包原语和通道」的库出一条；单独出现 `UIPasteboard`
  /// 或单独出现钱包 SDK 都不构成发现——前者每个应用都有复制功能，后者
  /// 可能就是个正常钱包。与 `buildIosCryptoFindings` 的取舍一致。
  static List<SecurityFinding> findings(List<IosDylibProfile> profiles) {
    final findings = <SecurityFinding>[];
    for (final profile in profiles) {
      if (!profile.hasWalletPrimitive) continue;
      final severity = (profile.addresses.isNotEmpty ||
              profile.capabilities.contains(IosDylibCapability.keyMaterial))
          ? SecuritySeverity.p2
          : SecuritySeverity.p3;
      final caps = [
        for (final capability
            in profile.capabilities.toList()
              ..sort((a, b) => a.index.compareTo(b.index)))
          capability.label,
      ];
      findings.add(SecurityFinding(
        // 单独的规则 id：证据归属到具体文件，与包级 IOS-CRYPTO-THEFT-RISK
        // 分开，diff / 处置时能只看「新注入的 dylib」这一条。
        ruleId: 'IOS-DYLIB-CRYPTO-CAPABILITY',
        platform: SecurityPlatform.ios,
        category: SecurityCategory.cryptoAsset,
        severity: severity,
        confidence: SecurityConfidence.independentCapability,
        finding: 'Bundled dylib ${profile.path} carries crypto-asset '
            'capabilities: ${caps.join(', ')}'
            '${profile.addresses.isEmpty ? '' : ' (plus '
                '${profile.addresses.length} hard-coded on-chain '
                'address${profile.addresses.length == 1 ? '' : 'es'})'}. '
            'A capability is not an action: a legitimate wallet SDK has the '
            'same primitives.',
        messageCode: 'crypto.theft_risk',
        messageArgs: {
          'signals': [
            '${_leaf(profile.path)} (${caps.join(', ')})',
          ],
          'addresses': [
            for (final hit in profile.addresses.take(8))
              '${hit.format.label}: ${hit.address}',
          ],
          'addressCount': profile.addresses.length,
          'blindSpots': const <String>[],
        },
        evidence: [
          for (final entry in profile.samples.entries)
            for (final sample in entry.value.take(2))
              SecurityEvidence(
                source: SecurityEvidenceSource.nativeSymbol,
                location: profile.path,
                detail: '${entry.key.label}: ${_clip(sample)}',
              ),
          for (final hit in profile.addresses.take(4))
            SecurityEvidence(
              source: SecurityEvidenceSource.nativeSymbol,
              location: profile.path,
              detail: 'hard-coded ${hit.format.label} address: ${hit.address}',
            ),
        ],
        recommendation:
            'Check whether this dylib was injected outside Frameworks/, '
            'whether it reads UIPasteboard, and whether the hard-coded '
            'addresses match the app developer. Capability alone is not '
            'evidence of theft.',
      ));
    }
    return findings;
  }

  static final RegExp _urlPattern = RegExp(
    r'https?://([A-Za-z0-9._-]+)',
    caseSensitive: false,
  );

  static String _leaf(String path) {
    final index = path.lastIndexOf('/');
    return index < 0 ? path : path.substring(index + 1);
  }

  static String _clip(String value) =>
      value.length <= 80 ? value : '${value.substring(0, 77)}...';

  /// 抽 ASCII 可打印串（长度 ≥6）。Mach-O 的符号名、ObjC 选择子、C 字符串
  /// 都在这一段里；UTF-16 常量这里不处理——能力关键字是 ASCII，够用。
  static Iterable<String> _asciiStrings(Uint8List bytes, int limit) sync* {
    final buffer = <int>[];
    for (var i = 0; i < limit; i++) {
      final byte = bytes[i];
      if (byte >= 0x20 && byte <= 0x7e) {
        buffer.add(byte);
      } else {
        if (buffer.length >= _minStringLength) {
          yield latin1.decode(buffer);
        }
        buffer.clear();
      }
    }
    if (buffer.length >= _minStringLength) {
      yield latin1.decode(buffer);
    }
  }
}
