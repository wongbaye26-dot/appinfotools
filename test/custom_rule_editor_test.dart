// 规则编辑器：保存前必须走 `CustomRule.validate()`，坏正则不能落库。

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/widgets/custom_rule_editor.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child) => TranslationProvider(
      child: MaterialApp(home: Scaffold(body: child)),
    );

void main() {
  testWidgets('缺名称或坏正则时显示错误且不关闭', (tester) async {
    await tester.pumpWidget(_host(
      Builder(
        builder: (context) => TextButton(
          onPressed: () => CustomRuleEditorDialog.show(context),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // 名称留空 + 文本正则写坏。
    await tester.enterText(
      find.widgetWithText(TextField, t.rules.editor_pattern),
      '(',
    );
    await tester.tap(find.text(t.rules.editor_save));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.textContaining('name'), findsWidgets);
  });

  testWidgets('合法输入返回规则并带 CUSTOM- 前缀 id', (tester) async {
    CustomRule? saved;
    await tester.pumpWidget(_host(
      Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            saved = await CustomRuleEditorDialog.show(context);
          },
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, t.rules.editor_name),
      'secret token',
    );
    await tester.enterText(
      find.widgetWithText(TextField, t.rules.editor_pattern),
      r'SECRET_TOKEN=\w+',
    );
    await tester.tap(find.text(t.rules.editor_save));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.name, 'secret token');
    expect(saved!.findingRuleId, startsWith('CUSTOM-'));
    expect(saved!.kind, CustomRuleKind.textContent);
  });
}
