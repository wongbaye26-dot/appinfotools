// 真正的实例校验：黄金报告必须完整通过 v14 契约（含 additionalProperties:false）。
//
// 之前只有「键在不在」的断言，一份结构漂移的报告照样绿。现在用最小校验器
// 逐层比对类型与未知键。
import 'dart:convert';
import 'dart:io';

import 'package:analysis_model/schema_validation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('golden_gui.json 通过 v14 契约校验', () {
    final schema = jsonDecode(
      File('docs/contracts/analysis-report-v14.schema.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final report = jsonDecode(
      File('test/fixtures/report/golden_gui.json').readAsStringSync(),
    );

    final violations = validateJsonSchema(report, schema);
    expect(violations, isEmpty, reason: violations.take(10).join('\n'));
  });

  test('校验器不是摆设：多一个未知键必须报错', () {
    final schema = jsonDecode(
      File('docs/contracts/analysis-report-v14.schema.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final report = (jsonDecode(
            File('test/fixtures/report/golden_gui.json').readAsStringSync())
        as Map<String, dynamic>)
      ..['unexpectedKey'] = true;

    final violations = validateJsonSchema(report, schema);
    expect(violations, isNotEmpty);
    expect(violations.first.path, r'$.unexpectedKey');
  });
}
