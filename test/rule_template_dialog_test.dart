// 规则模板库对话框：列出预置模板、勾选后返回、已在配置中的标记，
// 以及按 id 合并到现有规则不产生重复。

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/utils/custom_rules_file.dart';
import 'package:apk_info_tool/widgets/rule_template_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(Widget child) => TranslationProvider(
      child: MaterialApp(home: Scaffold(body: child)),
    );

void main() {
  testWidgets('未选中时确认按钮禁用，勾选后按顺序返回所选模板', (tester) async {
    List<CustomRuleTemplate>? picked;
    await tester.pumpWidget(_host(
      Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            picked = await RuleTemplateLibraryDialog.show(context);
          },
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text(t.rules.templates_title), findsWidgets);
    expect(
      find.text(t.rules.tpl_cleartext_http_name),
      findsOneWidget,
    );

    // 没勾选时确认按钮不可点。
    final confirm = find.widgetWithText(
      FilledButton,
      t.rules.templates_add_selected(count: '0'),
    );
    expect(confirm, findsOneWidget);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

    // 先勾第二项，再勾第一项；返回结果应按模板库顺序，而不是点击顺序。
    await tester.tap(find.text(t.rules.tpl_pem_asset_name));
    await tester.pump();
    await tester.tap(find.text(t.rules.tpl_cleartext_http_name));
    await tester.pumpAndSettle();

    await tester.tap(
      find.widgetWithText(
        FilledButton,
        t.rules.templates_add_selected(count: '2'),
      ),
    );
    await tester.pumpAndSettle();

    expect(picked, isNotNull);
    expect(picked!.map((e) => e.id).toList(), [
      'cleartext_http',
      'pem_asset',
    ]);
  });

  testWidgets('已在配置中的模板显示标记', (tester) async {
    await tester.pumpWidget(_host(
      Builder(
        builder: (context) => TextButton(
          onPressed: () => RuleTemplateLibraryDialog.show(
            context,
            existingRuleIds: const {'tpl-pem_asset'},
          ),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text(t.rules.templates_in_profile), findsOneWidget);
  });

  test('模板名称与说明有本地化，未知模板回落到英文兜底', () {
    final known = CustomRuleTemplates.byId('pem_asset')!;
    expect(ruleTemplateName(t, known), t.rules.tpl_pem_asset_name);
    expect(ruleTemplateDescription(t, known), t.rules.tpl_pem_asset_desc);

    const unknown = CustomRuleTemplate(
      id: 'unknown',
      kind: CustomRuleKind.filePath,
      pattern: 'assets/*.txt',
      severity: SecuritySeverity.p3,
      category: SecurityCategory.other,
      defaultName: 'Fallback name',
      defaultDescription: 'Fallback desc',
    );
    expect(ruleTemplateName(t, unknown), 'Fallback name');
    expect(ruleTemplateDescription(t, unknown), 'Fallback desc');
  });

  test('重复加入同一模板按 id 覆盖，不会重复', () {
    final template = CustomRuleTemplates.byId('sqlite_asset')!;
    final first = template.toRule();
    final mergedOnce = mergeCustomRules(const [], [first]);
    expect(mergedOnce, hasLength(1));

    final edited = template.toRule(name: '我改过的名字');
    final mergedTwice = mergeCustomRules(mergedOnce, [edited]);
    expect(mergedTwice, hasLength(1));
    expect(mergedTwice.single.id, template.ruleId);
    expect(mergedTwice.single.name, '我改过的名字');
  });
}
