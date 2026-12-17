// schema v16：报告写入 SBOM 组件与离线漏洞（可跨次比较的归一化身份）。

import 'dart:convert';

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/models/analysis/package_analysis_result.dart';
import 'package:apk_info_tool/utils/analysis_report.dart';
import 'package:apk_info_tool/utils/report_extras.dart';
import 'package:flutter_test/flutter_test.dart';

Component _component(String name, String? version,
        {List<String> licenses = const []}) =>
    Component.create(
      name: name,
      version: version,
      ecosystem: ComponentEcosystem.generic,
      platform: ComponentPlatform.android,
      identification: ComponentIdentificationMethod.ruleMatch,
      licenses: licenses,
    );

void main() {
  final t = AppLocale.en.buildSync();

  PackageAnalysisResult result() => PackageAnalysisResult(
        fileName: const FieldValue<String>.extracted(
          'demo.apk',
          source: FieldSource.fileSystem,
        ),
        fileSize: const FieldValue<int>.extracted(
          1024,
          source: FieldSource.fileSystem,
        ),
        platform: PackagePlatform.android,
        android: null,
        ios: null,
        diagnostics: const [],
      );

  test('带 components 时写入 sbom.components 与计数', () {
    final extras = ReportExtras(
      components: [_component('alpha', '1.0.0'), _component('beta', null)],
    );
    final json = AnalysisReport.renderJson(
      result(),
      t: t,
      extras: extras,
      generatedAt: DateTime.utc(2026, 11, 28),
    );
    final map = jsonDecode(json) as Map<String, dynamic>;
    expect(map['reportSchemaVersion'], 16);
    final sbom = map['sbom'] as Map<String, dynamic>;
    expect(sbom['componentCount'], 2);
    final components = sbom['components'] as List;
    expect((components.first as Map)['name'], 'alpha');
    expect((components.first as Map)['version'], '1.0.0');
    expect((components.last as Map)['version'], isNull);
  });

  test('没有 components 时 sbom 整键不出现', () {
    final json = AnalysisReport.renderJson(
      result(),
      t: t,
      extras: const ReportExtras(),
      generatedAt: DateTime.utc(2026, 11, 28),
    );
    expect(json.contains('"sbom"'), isFalse);
  });

  test('securityOnly 不写 sbom', () {
    final json = AnalysisReport.renderJson(
      result(),
      t: t,
      extras: ReportExtras(components: [_component('alpha', '1.0.0')]),
      securityOnly: true,
      generatedAt: DateTime.utc(2026, 11, 28),
    );
    expect(json.contains('"sbom"'), isFalse);
  });

  test('Markdown 带 SBOM 组件表', () {
    final markdown = AnalysisReport.render(
      result(),
      t,
      extras: ReportExtras(components: [_component('alpha', '1.0.0')]),
      generatedAt: DateTime.utc(2026, 11, 28),
    );
    expect(markdown, contains('SBOM components'));
    expect(markdown, contains('alpha'));
    expect(markdown, contains('1.0.0'));
  });

  test('组件许可证写入 JSON 与 Markdown 表格并附说明', () {
    final extras = ReportExtras(
      components: [
        _component('sdk', '1.2.3', licenses: ['Apache-2.0', 'MIT']),
      ],
    );
    final json = AnalysisReport.renderJson(
      result(),
      t: t,
      extras: extras,
      generatedAt: DateTime.utc(2026, 11, 28),
    );
    final map = jsonDecode(json) as Map<String, dynamic>;
    final component =
        ((map['sbom'] as Map<String, dynamic>)['components'] as List).single
            as Map<String, dynamic>;
    expect(component['licenses'], ['Apache-2.0', 'MIT']);

    final markdown = AnalysisReport.render(
      result(),
      t,
      extras: extras,
      generatedAt: DateTime.utc(2026, 11, 28),
    );
    expect(markdown, contains('| Component | Version | License | purl |'));
    expect(markdown, contains('Apache-2.0, MIT'));
    expect(markdown, contains(t.sbom.license_note));
  });
}
