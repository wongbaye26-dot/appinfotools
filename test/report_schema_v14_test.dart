import 'dart:convert';
import 'dart:io';

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/utils/analysis_report.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('v14 报告契约与常量版本一致（含 SBOM 组件）', () {
    expect(AnalysisReport.reportSchemaVersion, 14);
    // GUI、CLI 与共享常量必须是同一个版本号。
    expect(ReportSchema.version, 14);
    final schema = jsonDecode(
      File('docs/contracts/analysis-report-v14.schema.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final props = schema['properties'] as Map<String, dynamic>;
    expect(
      (props['reportSchemaVersion'] as Map<String, dynamic>)['const'],
      14,
    );
    expect(props.containsKey('analysisRun'), isTrue);
    expect(props.containsKey('findings'), isTrue);
    expect(props.containsKey('security'), isTrue);
    // v10 新增：权限分级与库识别（均可选，未采集时不出现）
    expect(props.containsKey('libraries'), isTrue);
    // v13 新增：误报处置（可选）
    expect(props.containsKey('dispositions'), isTrue);
    final application = props['application'] as Map<String, dynamic>;
    expect(
      (application['properties'] as Map<String, dynamic>)
          .containsKey('permissionDetails'),
      isTrue,
    );
    final defs = schema[r'$defs'] as Map<String, dynamic>;
    expect(defs.containsKey('evidenceId'), isTrue);
    expect(defs.containsKey('analysisRun'), isTrue);
    expect(defs.containsKey('evidence'), isTrue);
    expect(defs.containsKey('libraryGroup'), isTrue);
    // v11 新增：包内证书事实（可选键，null 不出现）
    expect(props.containsKey('signatureSummary'), isTrue);
    expect(defs.containsKey('certificate'), isTrue);
  });

  test('契约里声明的顶层键都在 ReportSchema 的清单里', () {
    final schema = jsonDecode(
      File('docs/contracts/analysis-report-v14.schema.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final declared = (schema['properties'] as Map<String, dynamic>).keys;
    expect(ReportSchema.contractKeys, containsAll(declared));
  });
}
