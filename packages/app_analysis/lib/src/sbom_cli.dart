// CLI 的 SBOM 输出（V3 F03 / F09 补齐）。
//
// 复用 `analysis_model` 的 CycloneDxBuilder / SpdxBuilder：GUI 与 CLI 导出
// 必须同一种清单，否则同一个包在两侧得到不同序列号与字段。
//
// 组件来源：CLI 的 `json['libraries']`（LibChecker 分组）。原生库 / 组件 /
// DEX 三类分组都算「存在证据」，与 GUI 的 SbomBuilder.fromLibraryReport 同语义。

import 'dart:convert';

import 'package:analysis_model/analysis_model.dart';

class CliSbom {
  CliSbom._();

  static const String toolVersion = '0.1.0';

  /// 把 CLI 结果里的 `vulnerabilities.hits` 转成 CycloneDX 漏洞条目。
  ///
  /// 只在 `--vuln` 真的跑过时才有内容；`database.loaded == false` 时
  /// 上层不会写出这个键，这里也就拿到 null。
  static List<SbomVulnerability> vulnerabilitiesFrom(
    Map<String, dynamic> json,
  ) {
    final block = json['vulnerabilities'];
    if (block is! Map) return const [];
    final hits = block['hits'];
    if (hits is! List) return const [];
    return [
      for (final hit in hits)
        if (hit is Map)
          SbomVulnerability(
            id: hit['id']?.toString() ?? 'unknown',
            purl: hit['purl']?.toString() ?? '',
            version: hit['version']?.toString(),
            summary: hit['summary']?.toString(),
            severity: hit['severity']?.toString(),
            cvssVector: hit['cvssVector']?.toString(),
            cvssScore: hit['cvssScore'] is num
                ? (hit['cvssScore'] as num).toDouble()
                : null,
            aliases: [
              for (final alias in (hit['aliases'] as List?) ?? const [])
                alias.toString(),
            ],
          ),
    ];
  }

  /// 从 CLI 结果里的库识别分组与包内清单组件提炼组件。
  static List<SbomComponent> componentsFrom(Map<String, dynamic> json) => [
    ..._libraryComponents(json),
    ..._packageComponents(json),
  ];

  static List<SbomComponent> _libraryComponents(Map<String, dynamic> json) {
    final libraries = json['libraries'];
    if (libraries is! Map) return const [];
    final components = <SbomComponent>[];
    void addGroups(Object? groups, String kind) {
      if (groups is! List) return;
      for (final group in groups) {
        if (group is! Map) continue;
        final label = group['label']?.toString();
        if (label == null || label.trim().isEmpty) continue;
        final ruleId = group['ruleId']?.toString();
        final count = group['count']?.toString();
        components.add(
          SbomComponent(
            name: label,
            purl: 'pkg:generic/${_encode(label)}',
            properties: {
              'appinfotool:matchKind': kind,
              if (ruleId != null) 'appinfotool:ruleId': ruleId,
              if (count != null) 'appinfotool:hitCount': count,
            },
          ),
        );
      }
    }

    addGroups(libraries['native'], 'nativeLibrary');
    addGroups(libraries['components'], 'component');
    addGroups(libraries['dex'], 'dexPackage');
    return components;
  }

  /// 包内结构化清单组件（`packages` 键，含许可证声明）。
  static List<SbomComponent> _packageComponents(Map<String, dynamic> json) {
    final packages = json['packages'];
    if (packages is! List) return const [];
    final components = <SbomComponent>[];
    for (final raw in packages) {
      if (raw is! Map) continue;
      final name = raw['name']?.toString().trim();
      if (name == null || name.isEmpty) continue;
      components.add(
        SbomComponent(
          name: name,
          version: raw['version']?.toString(),
          purl: raw['purl']?.toString(),
          licenses: [
            for (final license in (raw['licenses'] as List?) ?? const [])
              if (license is String && license.trim().isNotEmpty)
                license.trim(),
          ],
          properties: {
            if (raw['id'] != null) 'appinfotool:componentId': '${raw['id']}',
            if (raw['ecosystem'] != null)
              'appinfotool:ecosystem': '${raw['ecosystem']}',
            if (raw['identification'] != null)
              'appinfotool:identification': '${raw['identification']}',
          },
        ),
      );
    }
    return components;
  }

  static DateTime? _timestamp(Map<String, dynamic> json) =>
      DateTime.tryParse(json['generatedAt']?.toString() ?? '')?.toUtc();

  static String cyclonedx(Map<String, dynamic> json) {
    final info = _appInfo(json);
    final bom = CycloneDxBuilder.buildCycloneDx(
      appName: info.name,
      appVersion: info.version,
      packageName: info.packageName,
      packageSha256: info.sha256,
      components: componentsFrom(json),
      vulnerabilities: vulnerabilitiesFrom(json),
      toolVersion: toolVersion,
      timestamp: _timestamp(json),
    );
    return CycloneDxBuilder.toJsonString(bom);
  }

  static String spdx(Map<String, dynamic> json) {
    final info = _appInfo(json);
    final components = <Component>[];
    final packages = json['packages'];
    if (packages is List) {
      for (final raw in packages) {
        if (raw is! Map) continue;
        try {
          components.add(Component.fromJson(raw.cast<String, Object?>()));
        } catch (_) {
          // 畸形条目跳过，不让整份清单失败。
        }
      }
    }
    for (final component in _libraryComponents(json)) {
      components.add(
        Component.create(
          name: component.name,
          ecosystem: ComponentEcosystem.generic,
          platform: ComponentPlatform.unknown,
          sourceArtifacts: const [],
        ),
      );
    }
    final document = SpdxBuilder.build(
      appName: info.name,
      appVersion: info.version,
      packageName: info.packageName,
      packageSha256: info.sha256,
      components: components,
      toolVersion: toolVersion,
      timestamp: _timestamp(json),
    );
    return const JsonEncoder.withIndent('  ').convert(document);
  }

  static ({String name, String? version, String? packageName, String? sha256})
  _appInfo(Map<String, dynamic> json) {
    final package = json['package'];
    final file = json['file'];
    String? field(Object? map, String key) =>
        map is Map ? map[key]?.toString() : null;
    final name =
        field(package, 'label') ??
        field(package, 'displayName') ??
        field(package, 'name') ??
        'unknown';
    return (
      name: name,
      version: field(package, 'versionName'),
      packageName: field(package, 'name'),
      sha256: field(file, 'sha256'),
    );
  }

  static String _encode(String value) {
    const unreserved =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final buffer = StringBuffer();
    for (final byte in utf8.encode(value)) {
      final char = String.fromCharCode(byte);
      buffer.write(
        unreserved.contains(char)
            ? char
            : '%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}',
      );
    }
    return buffer.toString();
  }
}
