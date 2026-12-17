// CycloneDX 1.5 组件清单（V3 F03 3.4）。
//
// 为什么只做「组件清单」：CycloneDX 的漏洞/依赖图需要外部数据源，本项目
// 离线运行、没有漏洞库（F08 才做）；硬塞空的 vulnerabilities 会让工具
// 显示「0 漏洞」，那比不写更误导。
//
// 放在 analysis_model 而不是应用层：CLI 与 GUI 必须导出同一种清单，否则
// 同一个包在两侧得到不同序列号与字段，消费方无法比对。

import 'dart:convert';

import 'package:crypto/crypto.dart';

/// 一个待写入 SBOM 的组件（与应用自身解耦，便于单测）。
class SbomComponent {
  final String name;
  final String? version;
  final String? purl;

  /// 包内清单声明的许可证原文（空列表表示没有声明，不是「无许可证」）。
  ///
  /// CycloneDX 里写 `licenses[].license.name` 而不是 `id`：这些字符串来自
  /// 清单原文，未必是合法 SPDX 标识，写进 `id` 会被校验器判为无效。
  final List<String> licenses;
  final Map<String, String> properties;

  const SbomComponent({
    required this.name,
    this.version,
    this.purl,
    this.licenses = const [],
    this.properties = const {},
  });
}

/// SBOM 里的一条漏洞（CycloneDX `vulnerabilities[]` 的输入）。
///
/// 只带**清单能表达**的字段：严重度、描述、CVSS、受影响的组件引用。
/// 没有 CVSS 分数就不写 `ratings.score` —— 用严重度字符串猜分数会让
/// 消费方把它当成真实评分。
class SbomVulnerability {
  const SbomVulnerability({
    required this.id,
    required this.purl,
    this.version,
    this.summary,
    this.severity,
    this.cvssVector,
    this.cvssScore,
    this.aliases = const [],
  });

  final String id;
  final String purl;
  final String? version;
  final String? summary;
  final String? severity;
  final String? cvssVector;

  /// 数据源直接给出的 CVSS 基础分；没有就不写 `ratings.score`。
  final double? cvssScore;
  final List<String> aliases;

  /// CycloneDX 用 `affects[].ref` 指向 component 的 `bom-ref`。
  String get ref => version == null ? purl : '$purl@$version';

  Map<String, dynamic> toJson() => {
        'id': id,
        'source': {'name': 'AppInfoTool offline OSV'},
        if (summary != null) 'description': summary,
        if (severity != null)
          'ratings': [
            {
              'severity': _severity(severity!),
              if (cvssVector != null) 'vector': cvssVector,
              if (cvssScore != null) 'score': cvssScore,
              'method': 'other',
            },
          ],
        if (aliases.isNotEmpty)
          'properties': [
            for (final alias in aliases)
              {'name': 'appinfotool:alias', 'value': alias},
          ],
        'affects': [
          {'ref': ref},
        ],
      };

  /// CycloneDX 的严重度枚举不接受 `moderate`；映射到 `medium`。
  static String _severity(String raw) => switch (raw.toLowerCase()) {
        'critical' => 'critical',
        'high' => 'high',
        'moderate' || 'medium' => 'medium',
        'low' => 'low',
        _ => 'unknown',
      };
}

class CycloneDxBuilder {
  static const String specVersion = '1.5';

  /// 生成 CycloneDX 1.5 JSON（Map，调用方负责编码）。
  static Map<String, dynamic> buildCycloneDx({
    required String appName,
    required List<SbomComponent> components,
    String? appVersion,
    String? packageName,
    String? packageSha256,
    String? toolVersion,
    DateTime? timestamp,
    String? serialNumber,
    List<SbomVulnerability> vulnerabilities = const [],
  }) {
    final at = (timestamp ?? DateTime.now()).toUtc();
    final appRef = packageName == null
        ? 'app'
        : 'pkg:generic/${_encode(packageName)}@${_encode(appVersion ?? 'unknown')}';

    return {
      'bomFormat': 'CycloneDX',
      'specVersion': specVersion,
      'serialNumber': serialNumber ??
          _serial(
            [appName, appVersion ?? '', packageName ?? '', packageSha256 ?? '']
                .join('|'),
          ),
      'version': 1,
      'metadata': {
        'timestamp': at.toIso8601String(),
        'tools': [
          {
            'vendor': 'AppInfoTool',
            'name': 'AppInfoTool',
            if (toolVersion != null) 'version': toolVersion,
          },
        ],
        'component': {
          'type': 'application',
          'bom-ref': appRef,
          'name': appName,
          if (appVersion != null) 'version': appVersion,
          if (packageName != null) 'purl': appRef,
        },
        'properties': [
          if (packageSha256 != null)
            {'name': 'appinfotool:packageSha256', 'value': packageSha256},
        ],
      },
      if (vulnerabilities.isNotEmpty)
        'vulnerabilities': [
          for (final vulnerability in vulnerabilities) vulnerability.toJson(),
        ],
      'components': [
        for (final component in components)
          () {
            final purl = component.purl ??
                'pkg:generic/${_encode(component.name)}'
                    '${component.version == null ? '' : '@${_encode(component.version!)}'}';
            return {
              'type': 'library',
              'bom-ref': purl,
              'name': component.name,
              if (component.version != null) 'version': component.version,
              'purl': purl,
              if (component.licenses.isNotEmpty)
                'licenses': [
                  for (final license in component.licenses)
                    {
                      'license': {'name': license},
                    },
                ],
              if (component.properties.isNotEmpty)
                'properties': [
                  for (final entry in component.properties.entries)
                    {'name': entry.key, 'value': entry.value},
                ],
            };
          }(),
      ],
    };
  }

  static String toJsonString(Map<String, dynamic> bom) =>
      const JsonEncoder.withIndent('  ').convert(bom);

  /// 稳定序列号：同样输入得到同样 UUID，便于跨次比对「同一份清单」。
  static String _serial(String seed) {
    final hex = sha256.convert(utf8.encode(seed)).toString();
    final s = '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '5${hex.substring(13, 16)}-'
        'a${hex.substring(17, 20)}-${hex.substring(20, 32)}';
    return 'urn:uuid:$s';
  }

  /// purl 段编码：只保留 RFC3986 非保留字符。
  static String _encode(String value) {
    const unreserved =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final buffer = StringBuffer();
    for (final byte in utf8.encode(value)) {
      final char = String.fromCharCode(byte);
      buffer.write(unreserved.contains(char)
          ? char
          : '%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}');
    }
    return buffer.toString();
  }
}
