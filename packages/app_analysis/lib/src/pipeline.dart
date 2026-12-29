import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:apk_parser/apk_parser.dart';
import 'package:analysis_model/analysis_model.dart';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:ipa_parser/ipa_parser.dart';
import 'package:path/path.dart' as p;

import 'call_graph_cli.dart';
import 'secret_cli.dart';

/// 无头分析：不启动 Flutter，直接产出机器可读结果。
///
/// 与 GUI 的关系：复用同一批解析包（`apk_parser` / `analysis_model`），
/// 但**不**复用 GUI 的翻译与报告渲染层（它们依赖 Flutter）。因此输出是
/// 独立的 `appinfotool.cli.v1` 结构，字段语义与报告一致，但文案不本地化。
class AnalysisOutcome {
  final Map<String, dynamic> json;

  const AnalysisOutcome(this.json);

  @override
  String toString() => const JsonEncoder.withIndent('  ').convert(json);
}

/// 分析入口。
/// 只保留最后一个摘要的 `Sink`：`crypto` 的分块 API 需要一个 Sink，
/// 而包内没有 `package:convert` 的 `AccumulatorSink`。
class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}

class HeadlessAnalyzer {
  HeadlessAnalyzer._();

  /// CLI 结构版本；字段语义变化时升级。
  static const String schemaVersion = 'appinfotool.cli.v1';

  /// 默认最多扫描的原生库个数（按大小取前 N 个）。
  static const int maxNativeLibraries = 16;

  static Future<AnalysisOutcome?> analyze(
    String filePath, {
    String? rulesPath,
    DateTime? generatedAt,
    bool scanSecrets = false,
    bool callGraph = false,
    String? vulnerabilityDbPath,
    String? vulnerabilityNvdPath,
  }) async {
    final file = File(filePath);
    if (!file.existsSync()) {
      throw SignalException('文件不存在：$filePath');
    }
    final lower = filePath.toLowerCase();
    if (lower.endsWith('.ipa')) {
      return _analyzeIpa(file, generatedAt);
    }
    if (lower.endsWith('.aab')) {
      return _analyzeAab(file, generatedAt);
    }

    final sha256Hex = _sha256OfFile(file);
    // 只有分包容器才需要先解压出 base APK；普通 APK 直接交给 ApkReader，
    // 避免把几十 MB 的整包再读一遍、再解码一遍（大包上这是数百毫秒和
    // 一整份堆内存）。
    Archive? archive;
    Uint8List? baseBytes;
    if (_isSplitArchive(filePath)) {
      archive = ZipDecoder().decodeBytes(file.readAsBytesSync(), verify: false);
      baseBytes = _baseApkBytes(archive);
    }

    final reader = ApkReader();
    final ArchiveOpenResult open;
    if (baseBytes != null) {
      open = reader.openBytes(baseBytes);
    } else {
      open = await reader.open(filePath);
    }
    if (!open.isOk) {
      throw SignalException('无法打开安装包：${open.description}');
    }

    try {
      final meta = await reader.parse();
      if (meta == null) {
        throw SignalException(
          reader.manifestFailure ?? 'AndroidManifest.xml 未解析',
        );
      }

      final dexBytes = <DexBytes>[];
      final nativeBytes = <NativeLibraryBytes>[];
      final nativeAll = <(String, int)>[];
      for (final entry in reader.archive?.files ?? const <ArchiveFile>[]) {
        if (!entry.isFile) continue;
        final name = entry.name;
        if (RegExp(r'^classes\d*\.dex$').hasMatch(name)) {
          final read = reader.readFile(name);
          if (read != null) dexBytes.add(DexBytes(name, read));
        } else if (name.startsWith('lib/') && name.endsWith('.so')) {
          nativeAll.add((name, entry.size));
        }
      }
      nativeAll.sort((a, b) => b.$2.compareTo(a.$2));
      for (final (name, _) in nativeAll.take(maxNativeLibraries)) {
        final read = reader.readFile(name);
        if (read != null) nativeBytes.add(NativeLibraryBytes(name, read));
      }

      final security = AndroidSecurityAudit.audit(
        meta: meta,
        dexEntries: dexBytes,
        nativeEntries: nativeBytes,
        manifestParsed: true,
      );

      final rules = _loadRules(rulesPath);
      LibraryReport? libraries;
      if (rules != null) {
        var signals = DexLibrarySignals.empty;
        for (final dex in dexBytes) {
          signals = signals.merge(DexLibraryScanner.scan(dex.bytes));
        }
        libraries = LibraryDetector.detect(
          rules: rules,
          packageName: meta.packageName ?? '',
          nativeLibraries: [
            for (final (name, size) in nativeAll)
              NativeLibraryEntry(
                name: p.basename(name),
                path: name,
                abi: p.split(name).length > 2 ? p.split(name)[1] : '-',
                size: size,
              ),
          ],
          components: meta.components,
          dex: signals,
          archiveEntries: {
            for (final entry in reader.archive?.files ?? const <ArchiveFile>[])
              if (entry.isFile) entry.name,
          },
        );
      }

      final apkArchive = reader.archive;
      final manifestComponents = ManifestComponentCatalog.fromManifests(
        mavenArtifacts: meta.mavenArtifacts,
        npmPackages: apkArchive == null
            ? const []
            : NpmPackageReader.read(apkArchive),
        pypiPackages: apkArchive == null
            ? const []
            : PypiPackageReader.read(apkArchive),
        artifactPath: filePath,
      );

      final signature = _readSignature(filePath);

      Map<String, dynamic>? vulnerabilities;
      if (vulnerabilityDbPath != null) {
        final dbFile = File(vulnerabilityDbPath);
        if (!dbFile.existsSync()) {
          throw SignalException('漏洞库文件不存在：$vulnerabilityDbPath');
        }
        final database = OfflineVulnerabilityDatabase.parse(
          dbFile.readAsStringSync(),
        );
        // 可选的 NVD 富化：只补 CVSS 分数/引用/时间，不参与坐标匹配。
        var effective = database;
        if (vulnerabilityNvdPath != null) {
          final nvdFile = File(vulnerabilityNvdPath);
          if (!nvdFile.existsSync()) {
            throw SignalException('NVD 富化文件不存在：$vulnerabilityNvdPath');
          }
          final nvd = OfflineVulnerabilityDatabase.parse(
            nvdFile.readAsStringSync(),
          );
          if (nvd.enrichmentCount == 0) {
            throw SignalException(
              'NVD 富化文件里没有解析出任何 NVD 记录：$vulnerabilityNvdPath',
            );
          }
          effective = database.enrichedWith(nvd);
        }
        final coordinates = <VulnerabilityCoordinate>[
          for (final artifact in meta.mavenArtifacts)
            if ((artifact.version ?? '').trim().isNotEmpty)
              VulnerabilityCoordinate(
                purl:
                    'pkg:maven/${artifact.groupId.toLowerCase()}/${artifact.artifactId.toLowerCase()}',
                version: artifact.version!.trim(),
                label: artifact.coordinate,
                ecosystem: 'maven',
              ),
          if (apkArchive != null)
            for (final package in NpmPackageReader.read(apkArchive))
              for (final purl in package.puris)
                VulnerabilityCoordinate(
                  purl: purl,
                  version: package.version,
                  label: package.name,
                  ecosystem: 'npm',
                ),
          if (apkArchive != null)
            for (final package in PypiPackageReader.read(apkArchive))
              VulnerabilityCoordinate(
                purl: package.purl,
                version: package.version,
                label: package.name,
                ecosystem: 'pypi',
              ),
        ];
        vulnerabilities = {
          'database': {
            'source': OfflineVulnerabilityDatabase.sourceLabel,
            'entries': effective.vulnerabilities.length,
            'enrichmentEntries': effective.enrichmentCount,
          },
          'componentCount': coordinates.length,
          'hits': [
            for (final hit in matchVulnerabilityCoordinates(
              effective,
              coordinates,
            ))
              hit.toJson(),
          ],
        };
      }

      final json = <String, dynamic>{
        'schema': schemaVersion,
        'generatedAt': (generatedAt ?? DateTime.now().toUtc())
            .toIso8601String(),
        'tool': {'name': 'AppInfoTool CLI', 'version': '0.1.0'},
        'file': {
          'path': filePath,
          'size': file.lengthSync(),
          'sha256': sha256Hex,
          'archiveEntries': reader.archive?.files.where((e) => e.isFile).length,
        },
        'platform': 'android',
        'archiveType': baseBytes != null ? 'XAPK' : 'APK',
        'package': {
          'name': meta.packageName,
          'label': _resolveLabel(meta.label, reader.arscParser),
          'versionName': meta.versionName,
          'versionCode': meta.versionCode,
          'minSdk': meta.minSdkVersion,
          'targetSdk': meta.targetSdkVersion,
          'compileSdk': meta.compileSdkVersion,
        },
        'permissions': meta.permissions,
        // 包内结构化清单组件（Maven / npm / PyPI，含许可证声明）。
        'packages': [
          for (final component in manifestComponents) component.toJson(),
        ],
        'components': [
          for (final component in meta.components)
            {
              'type': component.type.elementName,
              'name': component.name,
              'exported': component.exported,
            },
        ],
        'dex': {'count': dexBytes.length, 'classes': _classCount(dexBytes)},
        'nativeLibraries': [
          for (final (name, size) in nativeAll) {'path': name, 'size': size},
        ],
        'signature': signature,
        if (vulnerabilities != null) 'vulnerabilities': vulnerabilities,
        'security': _securityJson(security),
        'libraries': libraries == null
            ? null
            : {
                'dataVersion': libraries.dataVersion,
                'identifiedSdks': libraries.sdkCount,
                'native': _groups(libraries.nativeGroups),
                'components': _groups(libraries.componentGroups),
                'dex': _groups(libraries.dexGroups),
                'kotlin': libraries.kotlin,
                'compose': libraries.compose,
              },
      };
      if (scanSecrets) {
        // 只有显式要求扫敏感信息时才解码整包：zip 的条目表需要完整归档，
        // 而这一步在普通分析里用不到。
        archive ??= ZipDecoder().decodeBytes(
          file.readAsBytesSync(),
          verify: false,
        );
        json['secrets'] = SecretCli.scanArchive(archive);
      }
      if (callGraph) {
        json['callGraph'] = CallGraphCli.build({
          for (final dex in dexBytes) dex.name: dex.bytes,
        });
      }
      return AnalysisOutcome(json);
    } finally {
      reader.close();
    }
  }

  /// iOS：只读静态事实（清单、URL scheme、隐私用途声明、框架、签名材料），
  /// 不做签名验证（与 GUI 的语义一致：验证交给 `codesign`）。
  /// `.aab`：只读 bundle 清单与结构事实。
  ///
  /// 与 GUI 保持同一取舍：**不做安全审计、不做库识别** —— AAB 没有签名块，
  /// 库识别需要 DEX 类集合而 AAB 的 DEX 在模块目录里；这两项硬凑会给出
  /// 看起来完整但不可信的结论。
  /// 流式算 SHA-256：分块读，避免把整个安装包读进内存再算。
  ///
  /// `sha256.convert` 需要完整字节，但哈希值只依赖顺序；大包（>100 MB）
  /// 上一次整读会让峰值内存翻倍，而这一步对结论没有额外信息。
  static String _sha256OfFile(File file) {
    final output = _DigestSink();
    final input = sha256.startChunkedConversion(output);
    final raf = file.openSync();
    try {
      final buffer = Uint8List(512 * 1024);
      while (true) {
        final read = raf.readIntoSync(buffer);
        if (read <= 0) break;
        input.add(
          read == buffer.length
              ? buffer
              : Uint8List.sublistView(buffer, 0, read),
        );
      }
    } finally {
      raf.closeSync();
    }
    input.close();
    return output.value!.toString();
  }

  /// 分包容器：需要先解出 base APK 才能读清单。
  static bool _isSplitArchive(String path) {
    final lower = path.toLowerCase();
    return lower.endsWith('.xapk') ||
        lower.endsWith('.apks') ||
        lower.endsWith('.apkm');
  }

  static Future<AnalysisOutcome?> _analyzeAab(
    File file,
    DateTime? generatedAt,
  ) async {
    final sha256Hex = _sha256OfFile(file);
    final info = await AabReader().read(file.path);
    if (info == null) {
      throw const SignalException('无法读取 AAB：bundle 清单缺失或损坏');
    }
    final json = <String, dynamic>{
      'schema': schemaVersion,
      'generatedAt': (generatedAt ?? DateTime.now().toUtc()).toIso8601String(),
      'tool': {'name': 'AppInfoTool', 'mode': 'headless'},
      'file': {
        'path': file.absolute.path,
        'size': file.lengthSync(),
        'sha256': sha256Hex,
      },
      'platform': 'android',
      'archiveType': 'AAB',
      'package': {
        'name': info.packageName,
        'displayName': info.label,
        'versionName': info.versionName,
        'versionCode': info.versionCode,
        'minSdk': info.minSdkVersion,
        'targetSdk': info.targetSdkVersion,
        'compileSdk': info.compileSdkVersion,
        'debuggable': info.applicationDebuggable,
        'labels': info.labels,
      },
      'permissions': info.usesPermissions,
      'features': [
        for (final feature in info.features)
          {'name': feature.name, 'required': feature.required},
      ],
      'components': [
        for (final component in info.components)
          {
            'type': component.type.elementName,
            'name': component.name,
            'exported': component.exported,
            'enabled': component.enabled,
            'permission': component.permission,
          },
      ],
      'dex': {'files': info.dexEntries.length, 'classes': null},
      'nativeLibraries': info.nativeLibraries.length,
      'signature': null,
      'security': null,
      'libraries': null,
      'limitations': [
        if (info.resourceFailure != null)
          {'code': 'aab.resources.unresolved', 'detail': info.resourceFailure},
        {
          'code': 'aab.noSigningBlock',
          'detail': 'AAB 不含 APK 签名块，签名需在生成 APK 后检查',
        },
      ],
    };
    return AnalysisOutcome(json);
  }

  static AnalysisOutcome _analyzeIpa(File file, DateTime? generatedAt) {
    final sha256Hex = _sha256OfFile(file);
    final archive = ZipDecoder().decodeBytes(
      file.readAsBytesSync(),
      verify: false,
    );
    // 与 GUI 共用 `ipa_parser` 的完整分析（含安全审计、嵌套二进制、布局、
    // 制品清单与加载链）；CLI 不注入官方基线库（无资源包），基线按
    // unavailable 处理，不冒充「已匹配」。
    final analysis = IpaAnalysisReader.analyze(archive, digest: _contentDigest);
    final mainApp = analysis.mainApp;
    if (mainApp == null) {
      throw const SignalException('.ipa 里没有找到 Payload/*.app 主应用');
    }
    final plist = analysis.infoPlist;
    if (plist == null) {
      throw const SignalException('无法解析 Info.plist');
    }
    final materials = analysis.signature;
    final usage = plist.privacyUsageDescriptions;
    final certificates = materials?.certificateChain?.certificates ?? const [];
    final security = analysis.security;

    return AnalysisOutcome({
      'schema': schemaVersion,
      'generatedAt': (generatedAt ?? DateTime.now().toUtc()).toIso8601String(),
      'tool': {'name': 'AppInfoTool CLI', 'version': '0.1.0'},
      'file': {
        'path': file.path,
        'size': file.lengthSync(),
        'sha256': sha256Hex,
        'archiveEntries': analysis.container.fileEntryCount,
      },
      'platform': 'ios',
      'package': {
        'name': _field(plist.bundleIdentifier),
        'label': _field(plist.displayName) ?? _field(plist.bundleName),
        'versionName': _field(plist.shortVersionString),
        'versionCode': null,
        'buildNumber': _field(plist.bundleVersion),
        'minimumOS': _field(plist.minimumOSVersion),
        'executable': _field(plist.executable),
        'deviceFamily': plist.deviceFamily.value ?? const <int>[],
      },
      'urlSchemes': plist.urlSchemes.value ?? const <String>[],
      'privacyUsageDescriptions': usage.value ?? const <String, String>{},
      'backgroundModes': plist.backgroundModes.value ?? const <String>[],
      'permissions': const <String>[],
      'components': const <Object>[],
      'frameworks': [
        for (final bundle in analysis.container.bundles)
          if (bundle.kind != IosBundleKind.mainApp)
            {
              'kind': bundle.kind.name,
              'name': bundle.name,
              'path': bundle.path,
              'files': bundle.fileCount,
            },
      ],
      'signature': {
        'hasCodeSignatureDirectory':
            materials?.hasCodeSignatureDirectory ?? false,
        'codeSignatureEntries':
            materials?.codeSignatureEntries ?? const <String>[],
        'hasEmbeddedProvision': materials?.hasEmbeddedProvision ?? false,
        'verificationStatus':
            (materials?.verificationStatus ?? SignatureStatus.unknown).name,
        'certificates': [
          for (final certificate in certificates)
            {
              'subject': certificate.subject,
              'issuer': certificate.issuer,
              'serialNumber': certificate.serialNumberHex,
              'notBefore': certificate.notBefore?.toIso8601String(),
              'notAfter': certificate.notAfter?.toIso8601String(),
              'sha256': certificate.sha256Fingerprint,
              'sha1': certificate.sha1Fingerprint,
              'md5': certificate.md5Fingerprint,
            },
        ],
      },
      'security': security == null ? null : _securityJson(security),
      'libraries': null,
    });
  }

  /// 安全审计结果的 CLI JSON 形状（Android / iOS 共用）。
  static Map<String, dynamic> _securityJson(
    SecurityAnalysisResult security,
  ) => {
    'engineVersion': security.engineVersion,
    'rulesVersion': security.rulesVersion,
    'findingCount': security.findings.length,
    'severityCounts': {
      for (final entry in security.countBySeverity().entries)
        entry.key.name: entry.value,
    },
    'findings': [
      for (final finding in security.findings)
        {
          'ruleId': finding.ruleId,
          'severity': finding.severity.name,
          'confidence': finding.confidence.name,
          'category': finding.category.name,
          'finding': finding.finding,
          // 建议与局限：GUI 报告一直有，CLI 人读报告（Markdown / HTML）
          // 与消费方此前拿不到。字段都在 GUI 报告的形状里。
          'recommendation': finding.recommendation,
          if (finding.limitation != null) 'limitation': finding.limitation,
          if (finding.messageCode != null) 'messageCode': finding.messageCode,
          if (finding.recommendationCode != null)
            'recommendationCode': finding.recommendationCode,
          if (finding.limitationCode != null)
            'limitationCode': finding.limitationCode,
          // 与 GUI 的处置 / 差异共用同一指纹算法；CLI 门禁的基线对比
          // 依赖它，不含归档路径与行号。
          'fingerprint': FindingFingerprint.of(
            ruleId: finding.ruleId,
            platform: finding.platform.name,
            location: finding.evidence.isEmpty
                ? null
                : finding.evidence.first.locationCode ??
                      finding.evidence.first.location,
            value: finding.evidence.isEmpty
                ? null
                : finding.evidence.first.detailCode,
          ),
          'evidence': [
            for (final evidence in finding.evidence)
              {
                'source': evidence.source.name,
                'location': evidence.location,
                'detail': evidence.detail,
              },
          ],
        },
    ],
    'coverage': [
      for (final entry in security.coverage.entries)
        {
          'id': entry.id,
          'status': entry.status.name,
          'covered': entry.covered,
          'limit': entry.limit,
          // 覆盖说明：GUI 报告一直带，CLI 报告此前只有 id/status/covered/limit，
          // 读者看不到「为什么部分覆盖 / 哪一步没跑」。
          if (entry.note != null) 'note': entry.note,
          if (entry.noteCode != null) 'noteCode': entry.noteCode,
          if (entry.noteArgs.isNotEmpty) 'noteArgs': entry.noteArgs,
        },
    ],
    'limitations': [for (final note in security.limitations) note.code],
  };

  /// 与 `lib/utils/content_digest.dart` 同口径：给 iOS 封印校验用。
  static String? _contentDigest(String algorithm, Uint8List bytes) {
    final data = bytes.isEmpty ? Uint8List(0) : bytes;
    switch (algorithm.toLowerCase()) {
      case 'sha256':
        return sha256.convert(data).toString();
      case 'sha1':
        return sha1.convert(data).toString();
      case 'sha512':
        return sha512.convert(data).toString();
      case 'md5':
        return md5.convert(data).toString();
      default:
        return null;
    }
  }

  static T? _field<T>(FieldValue<T> value) =>
      value.hasValue ? value.value : null;

  /// XAPK/APKM/APKS 的 base APK 在归档内；直接按外层归档分析会把
  /// `base.apk` 当成一个普通条目，清单读不到。
  static Uint8List? _baseApkBytes(Archive archive) {
    for (final name in const ['base.apk', 'android/base.apk']) {
      for (final entry in archive.files) {
        if (entry.isFile && entry.name == name) {
          return Uint8List.fromList(entry.content as List<int>);
        }
      }
    }
    return null;
  }

  /// 清单里的 label 常是 `@res/0x7f120074`；用同一份 `resources.arsc`
  /// 解析成文本，避免 CLI 与 GUI 显示不一致。
  static String? _resolveLabel(String? raw, ArscParser? arsc) {
    if (raw == null || raw.isEmpty) return raw;
    final match = RegExp(r'^@(?:res/)?0x([0-9a-fA-F]+)$').firstMatch(raw);
    if (match == null) return raw;
    final id = int.tryParse(match.group(1)!, radix: 16);
    if (id == null) return raw;
    final resolved = arsc?.getStringValue(id);
    // 读不到就保留原始引用：CLI 不猜名字（GUI 侧还有 aapt2 兜底）。
    return (resolved == null || resolved.isEmpty) ? raw : resolved;
  }

  static int? _classCount(List<DexBytes> dexes) {
    var total = 0;
    var read = false;
    for (final dex in dexes) {
      final structure = DexStructure.read(dex.name, dex.bytes);
      final section = structure.section('class_defs');
      if (section == null) continue;
      read = true;
      total += section.size;
    }
    return read ? total : null;
  }

  static List<Map<String, Object?>> _groups(List<LibraryGroup> groups) => [
    for (final group in groups.take(50))
      {
        'label': group.label,
        'iconId': group.iconId,
        'ruleId': group.rule.id,
        // `count` 是 CLI 既有字段（HTML / Markdown 的 Hits 列）；`hits` 与 GUI
        // 报告同形状，对齐报告只保留 `hits`（v16 契约的 libraryGroup 必填）。
        'count': group.count,
        'hits': [
          for (final hit in group.hits)
            {
              'name': hit.name,
              'source': hit.source.name,
              'abis': hit.abis,
              'sizeBytes': hit.size,
              if (hit.componentType != null)
                'componentType': hit.componentType!.name,
            },
        ],
      },
  ];

  /// 读 v2/v3/v3.1 证书（与 GUI 同一套解析）。
  static Map<String, dynamic>? _readSignature(String filePath) {
    try {
      final block = File(filePath).readAsBytesSync();
      final length = block.length;
      final schemes = parseApkSigningBlock(
        fileLength: length,
        read: (offset, size) =>
            Uint8List.fromList(block.sublist(offset, offset + size)),
      );
      if (schemes.certificates.isEmpty) {
        return {
          'schemes': schemes.schemeNames,
          'certificates': <Object>[],
          'failure': schemes.failure,
        };
      }
      final certificates = <Map<String, dynamic>>[];
      for (final certificate in schemes.certificates.take(8)) {
        try {
          final info = X509Parser.parse(certificate.der);
          if (info == null) continue;
          certificates.add({
            'scheme': certificate.scheme,
            'subject': info.subject,
            'issuer': info.issuer,
            'serialNumber': info.serialNumberHex,
            'notBefore': info.notBefore?.toIso8601String(),
            'notAfter': info.notAfter?.toIso8601String(),
            'signatureAlgorithm': info.signatureAlgorithm,
            'keyAlgorithm': info.publicKeyAlgorithm,
            'keySizeBits': info.publicKeyBits,
            'sha256': info.sha256Fingerprint,
            'sha1': info.sha1Fingerprint,
            'md5': info.md5Fingerprint,
          });
        } catch (_) {
          // 单张证书解析失败不影响其它证书。
        }
      }
      return {
        'schemes': schemes.schemeNames,
        'certificates': certificates,
        'failure': schemes.failure,
      };
    } catch (e) {
      return {
        'schemes': <String>[],
        'certificates': <Object>[],
        'failure': '$e',
      };
    }
  }

  /// 内置规则在仓库 `assets/libchecker/libchecker_v5.json`；CLI 不打包
  /// Flutter 资产，需要显式给路径，或从常见位置自动探测。
  static LibCheckerRules? _loadRules(String? rulesPath) {
    final candidates = [
      if (rulesPath != null) rulesPath,
      'assets/libchecker/libchecker_v5.json',
      p.join(
        p.dirname(p.dirname(Platform.resolvedExecutable)),
        'assets',
        'libchecker',
        'libchecker_v5.json',
      ),
    ];
    for (final candidate in candidates) {
      final file = File(candidate);
      if (!file.existsSync()) continue;
      try {
        final decoded = jsonDecode(file.readAsStringSync());
        if (decoded is Map) {
          return LibCheckerRules.fromBundle(Map<String, dynamic>.from(decoded));
        }
      } catch (_) {
        continue;
      }
    }
    return null;
  }
}

class SignalException implements Exception {
  const SignalException(this.message);

  final String message;

  @override
  String toString() => message;
}
