// CLI 原始输出（`appinfotool.cli.v1`）的契约校验。
//
// 对齐报告（v16）有专门的校验测试；原始 JSON 此前只有零散的字段断言，
// 没有按 `appinfotool-cli-v1.schema.json` 逐层校验。这里用真实夹具走一遍
// `HeadlessAnalyzer.analyze`（带规则 + 扫敏感信息），把契约钉住。
import 'dart:convert';
import 'dart:io';

import 'package:analysis_model/schema_validation.dart';
import 'package:app_analysis/app_analysis.dart';
import 'package:test/test.dart';

void main() {
  test('真实夹具的 CLI 原始输出通过 appinfotool-cli-v1 契约', () async {
    final schema =
        jsonDecode(
              File(
                '../../docs/contracts/appinfotool-cli-v1.schema.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;

    final outcome = await HeadlessAnalyzer.analyze(
      '../../test/fixtures/apk/icon-png.apk',
      rulesPath: '../../assets/libchecker/libchecker_v5.json',
      scanSecrets: true,
    );
    expect(outcome, isNotNull);
    final json = outcome!.json;

    expect(json['schema'], 'appinfotool.cli.v1');
    expect(json['security'], isA<Map>());
    expect(json['libraries'], isA<Map>());
    expect(json['secrets'], isA<Map>());
    expect((json['secrets'] as Map)['matches'], isA<List>());

    final violations = validateJsonSchema(json, schema);
    expect(violations, isEmpty, reason: violations.take(10).join('\n'));
  });
}
