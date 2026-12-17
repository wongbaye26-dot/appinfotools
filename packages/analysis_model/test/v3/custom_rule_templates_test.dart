// 预置规则模板库：每条模板都必须是合法规则，id 稳定且不重复。

import 'package:analysis_model/analysis_model.dart';
import 'package:test/test.dart';

void main() {
  group('CustomRuleTemplates', () {
    test('每条模板转成规则后都通过 validate()', () {
      expect(CustomRuleTemplates.all, isNotEmpty);
      for (final template in CustomRuleTemplates.all) {
        final rule = template.toRule();
        expect(
          rule.validate,
          returnsNormally,
          reason: '模板 ${template.id} 的规则不合法',
        );
        expect(rule.enabled, isTrue);
        expect(rule.kind, template.kind);
        expect(rule.pattern, template.pattern);
        expect(rule.severity, template.severity);
        expect(rule.category, template.category);
      }
    });

    test('id 唯一且规则 id 带 tpl- 前缀', () {
      final ids = CustomRuleTemplates.all.map((e) => e.id).toList();
      expect(ids.toSet().length, ids.length);
      final ruleIds = CustomRuleTemplates.all.map((e) => e.ruleId).toSet();
      expect(ruleIds.length, ids.length);
      for (final template in CustomRuleTemplates.all) {
        expect(template.ruleId, 'tpl-${template.id}');
        expect(template.toRule().findingRuleId, 'CUSTOM-tpl-${template.id}');
      }
    });

    test('byId 命中已有模板，未知 id 返回 null', () {
      expect(CustomRuleTemplates.byId('cleartext_http')?.ruleId,
          'tpl-cleartext_http');
      expect(CustomRuleTemplates.byId('not-a-template'), isNull);
    });

    test('toRule 允许覆盖名称与说明', () {
      final template = CustomRuleTemplates.byId('pem_asset')!;
      final rule = template.toRule(name: 'PEM 资产', description: '自定义说明');
      expect(rule.name, 'PEM 资产');
      expect(rule.description, '自定义说明');
      expect(rule.pattern, template.pattern);
      expect(rule.id, template.ruleId);

      final fallback = template.toRule();
      expect(fallback.name, template.defaultName);
      expect(fallback.description, template.defaultDescription);
    });

    test('规则类型覆盖四类声明式维度', () {
      final kinds = CustomRuleTemplates.all.map((e) => e.kind).toSet();
      expect(kinds, {
        CustomRuleKind.textContent,
        CustomRuleKind.filePath,
        CustomRuleKind.nativeLibrary,
        CustomRuleKind.permission,
      });
    });
  });
}
