// CLI 报告也要通过 v15 契约的实例校验（additionalProperties:false 之后）。
//
// 用真实夹具走一遍 HeadlessAnalyzer → buildGuiAlignedReport，避免合成输入
// 漏掉「真实解析才会出现的键」。
import 'dart:convert';
import 'dart:io';

import 'package:analysis_model/schema_validation.dart';
import 'package:app_analysis/app_analysis.dart';
import 'package:test/test.dart';

void main() {
  test('真实夹具的 CLI 报告通过 v15 契约', () async {
    final schema =
        jsonDecode(
              File(
                '../../docs/contracts/analysis-report-v15.schema.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;

    final outcome = await HeadlessAnalyzer.analyze(
      '../../test/fixtures/apk/icon-png.apk',
    );
    expect(outcome, isNotNull);
    final report = buildGuiAlignedReport(outcome!.json);

    final violations = validateJsonSchema(report, schema);
    expect(violations, isEmpty, reason: violations.take(10).join('\n'));
  });
}
