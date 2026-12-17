// SBOM 导出（V3 F03）：把库识别结果转成 CycloneDX 1.5 JSON。
//
// 序列化本体在 `analysis_model`（`CycloneDxBuilder`）：CLI 也要导出同一种
// 清单，两份实现会漂移。这里只保留「应用层如何从 LibraryReport 取组件」，
// 那部分依赖 `apk_parser`，不适合放进平台中立的 model 包。

import 'package:analysis_model/analysis_model.dart'
    show Component, CycloneDxBuilder, SbomComponent, SbomVulnerability;
import 'package:apk_parser/apk_parser.dart';

export 'package:analysis_model/analysis_model.dart'
    show SbomComponent, SbomVulnerability;

class SbomBuilder {
  static const String specVersion = CycloneDxBuilder.specVersion;

  /// 从归一化后的组件列表生成 SBOM 组件（与 SPDX 共用同一份身份）。
  static List<SbomComponent> fromComponents(List<Component> components) => [
        for (final component in components)
          SbomComponent(
            name: component.name,
            version: component.version,
            purl: component.purl,
            licenses: component.licenses,
            properties: {
              'appinfotool:componentId': component.id,
              for (final entry in component.relations.entries)
                'appinfotool:${entry.key.name}': entry.value.join(','),
            },
          ),
      ];

  /// 从库识别结果提炼组件：原生库 / 组件 / DEX 三类分组都算「存在证据」。
  static List<SbomComponent> fromLibraryReport(LibraryReport? libraries) {
    if (libraries == null) return const [];
    final components = <SbomComponent>[];
    void addGroup(LibraryGroup group, String kind) {
      components.add(
        SbomComponent(
          name: group.label,
          purl: 'pkg:generic/${_encode(group.label)}',
          properties: {
            'appinfotool:matchKind': kind,
            'appinfotool:ruleId': '${group.rule.id}',
            'appinfotool:hitCount': '${group.count}',
          },
        ),
      );
    }

    for (final group in libraries.nativeGroups) {
      addGroup(group, 'nativeLibrary');
    }
    for (final group in libraries.componentGroups) {
      addGroup(group, 'component');
    }
    for (final group in libraries.dexGroups) {
      addGroup(group, 'dexPackage');
    }
    return components;
  }

  static Map<String, dynamic> buildCycloneDx({
    required String appName,
    required List<SbomComponent> components,
    String? appVersion,
    String? packageName,
    String? packageSha256,
    String? toolVersion,
    List<SbomVulnerability> vulnerabilities = const [],
    DateTime? timestamp,
    String? serialNumber,
  }) =>
      CycloneDxBuilder.buildCycloneDx(
        appName: appName,
        components: components,
        vulnerabilities: vulnerabilities,
        appVersion: appVersion,
        packageName: packageName,
        packageSha256: packageSha256,
        toolVersion: toolVersion,
        timestamp: timestamp,
        serialNumber: serialNumber,
      );

  static String toJsonString(Map<String, dynamic> bom) =>
      CycloneDxBuilder.toJsonString(bom);

  static String _encode(String value) {
    const unreserved =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final buffer = StringBuffer();
    for (final byte in value.codeUnits) {
      final char = String.fromCharCode(byte);
      buffer.write(unreserved.contains(char)
          ? char
          : '%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}');
    }
    return buffer.toString();
  }
}
