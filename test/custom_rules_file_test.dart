import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/utils/custom_rules_file.dart';
import 'package:flutter_test/flutter_test.dart';

CustomRule _rule(String id, {bool enabled = true}) => CustomRule(
      id: id,
      name: 'Rule $id',
      kind: CustomRuleKind.textContent,
      pattern: 'secret-$id',
      severity: SecuritySeverity.p2,
      enabled: enabled,
    );

void main() {
  test('导出再导入保持字段', () {
    final encoded = CustomRulesFile.encode(
      [
        _rule('a'),
        _rule('b', enabled: false),
      ],
      exportedAt: DateTime.utc(2026, 11, 29),
    );

    final import = parseCustomRules(encoded);
    expect(import.total, 2);
    expect(import.skipped, isEmpty);
    expect(import.rules.map((r) => r.id), ['a', 'b']);
    expect(import.rules[1].enabled, isFalse);
    expect(import.rules.first.severity, SecuritySeverity.p2);
    expect(encoded, contains('appinfotool.custom-rules.v1'));
    expect(encoded, contains('2026-11-29T00:00:00.000Z'));
  });

  test('裸数组也能解析（手写文件的自然形态）', () {
    final import = parseCustomRules('''
[
  {"id": "x", "name": "X", "kind": "text_content", "pattern": "abc"}
]
''');
    expect(import.rules.single.id, 'x');
  });

  test('坏规则逐条跳过并说明第几项', () {
    final import = parseCustomRules('''
[
  {"id": "ok", "name": "好", "kind": "text_content", "pattern": "abc"},
  {"id": "", "name": "缺 id", "kind": "text_content", "pattern": "abc"},
  {"id": "bad-regex", "name": "坏正则", "kind": "text_content", "pattern": "("}
]
''');
    expect(import.total, 3);
    expect(import.rules.single.id, 'ok');
    expect(import.skipped, hasLength(2));
    expect(import.skipped.first, contains('第 2 项'));
    expect(import.skipped.last, contains('第 3 项'));
  });

  test('未知 kind 不猜成 glob，直接跳过', () {
    final import = parseCustomRules('''
[
  {"id": "x", "name": "X", "kind": "textContent", "pattern": "abc"}
]
''');
    expect(import.rules, isEmpty);
    expect(import.skipped.single, contains('未知的 kind'));
  });

  test('整份文件不合法时抛格式错误', () {
    expect(() => parseCustomRules('{oops'),
        throwsA(isA<CustomRulesFormatException>()));
    expect(() => parseCustomRules('{"schema": "x"}'),
        throwsA(isA<CustomRulesFormatException>()));
    expect(() => parseCustomRules('[]'),
        throwsA(isA<CustomRulesFormatException>()));
  });

  test('合并按 id 覆盖、新 id 追加、顺序保持', () {
    final merged = mergeCustomRules(
      [_rule('a'), _rule('b')],
      [_rule('b'), _rule('c')],
    );
    expect(merged.map((r) => r.id), ['a', 'b', 'c']);
    expect(merged, hasLength(3));
  });
}
