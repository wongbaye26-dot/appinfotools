import 'package:analysis_model/analysis_model.dart';
import 'package:test/test.dart';

void main() {
  group('CustomRule', () {
    test('校验：缺 id / name / pattern 都报错', () {
      expect(
        () => const CustomRule(
                id: '', name: 'x', kind: CustomRuleKind.filePath, pattern: 'a')
            .validate(),
        throwsA(isA<CustomRuleException>()),
      );
      expect(
        () => const CustomRule(
                id: 'a', name: ' ', kind: CustomRuleKind.filePath, pattern: 'a')
            .validate(),
        throwsA(isA<CustomRuleException>()),
      );
      expect(
        () => const CustomRule(
                id: 'a', name: 'n', kind: CustomRuleKind.filePath, pattern: '')
            .validate(),
        throwsA(isA<CustomRuleException>()),
      );
    });

    test('校验：文本规则的正则必须能编译', () {
      expect(
        () => const CustomRule(
          id: 'a',
          name: 'n',
          kind: CustomRuleKind.textContent,
          pattern: '([',
        ).validate(),
        throwsA(isA<CustomRuleException>()),
      );
      expect(
        () => const CustomRule(
          id: 'a',
          name: 'n',
          kind: CustomRuleKind.textContent,
          pattern: r'token=\w+',
        ).validate(),
        returnsNormally,
      );
    });

    test('JSON 往返保留全部字段', () {
      const rule = CustomRule(
        id: 'no-http',
        name: '明文 HTTP',
        description: '检查明文地址',
        kind: CustomRuleKind.textContent,
        pattern: r'http://',
        severity: SecuritySeverity.p2,
        category: SecurityCategory.network,
        enabled: false,
      );
      final restored = CustomRule.fromJson(rule.toJson());
      expect(restored.id, 'no-http');
      expect(restored.name, '明文 HTTP');
      expect(restored.description, '检查明文地址');
      expect(restored.kind, CustomRuleKind.textContent);
      expect(restored.pattern, r'http://');
      expect(restored.severity, SecuritySeverity.p2);
      expect(restored.category, SecurityCategory.network);
      expect(restored.enabled, isFalse);
      expect(restored.findingRuleId, 'CUSTOM-no-http');
    });

    test('未知 kind / severity 回落到安全默认值', () {
      final rule = CustomRule.fromJson({
        'id': 'a',
        'name': 'n',
        'kind': 'from-the-future',
        'pattern': '*',
        'severity': 'critical',
      });
      expect(rule.kind, CustomRuleKind.filePath);
      expect(rule.severity, SecuritySeverity.info);
      expect(rule.category, SecurityCategory.other);
    });
  });
}
