// 权限面板：表格式布局（权限 / 说明 / 风险三列）、过滤与保护级别。
//
// 断言用「可见文本 + 交互结果」，不依赖像素：语言切换与字体度量都会变，
// 但「READ_SMS 归到高风险」「自定义权限说明它不是框架权限」不会。

import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/utils/android_metadata.dart';
import 'package:apk_info_tool/widgets/android_permissions_panel.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await AndroidMetadata.instance.ensureLoaded();
  });

  Future<void> pump(WidgetTester tester, List<String> permissions) async {
    await tester.pumpWidget(
      ProviderScope(
        child: TranslationProvider(
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: SizedBox(
                  width: 900,
                  child: AndroidPermissionsPanel(permissions: permissions),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('说明与分析结果分列，说明不再并进风险分组', (tester) async {
    await pump(tester, const [
      'android.permission.READ_SMS',
      'android.permission.CAMERA',
      'android.permission.ACCESS_NETWORK_STATE',
      'com.example.permission.INTERNAL',
    ]);

    // 表头三列。
    expect(find.text('PERMISSION'), findsOneWidget);
    expect(find.text('DESCRIPTION'), findsOneWidget);
    expect(find.text('RISK'), findsOneWidget);

    // 工具条：总数 + 全部/各风险筛选 chip。
    expect(find.text('4 permissions'), findsOneWidget);
    expect(find.text('All 4'), findsOneWidget);
    expect(find.text('High risk 1'), findsOneWidget);
    expect(find.text('Sensitive 1'), findsOneWidget);
    expect(find.text('Normal 1'), findsOneWidget);
    expect(find.text('Unknown 1'), findsOneWidget);

    // 官方说明来自平台表；自定义权限明确说明不是框架权限。
    expect(find.textContaining('This app can read all SMS'), findsOneWidget);
    expect(find.text('Not an Android framework permission'), findsOneWidget);
  });

  testWidgets('点风险 chip 过滤，只剩该档权限', (tester) async {
    await pump(tester, const [
      'android.permission.READ_SMS',
      'android.permission.CAMERA',
    ]);

    await tester.tap(find.text('High risk 1'));
    await tester.pumpAndSettle();

    expect(find.text('READ_SMS'), findsOneWidget);
    expect(find.text('CAMERA'), findsNothing);
  });

  testWidgets('过滤框按权限名与说明过滤', (tester) async {
    await pump(tester, const [
      'android.permission.READ_SMS',
      'android.permission.CAMERA',
    ]);

    await tester.enterText(find.byType(TextField), 'camera');
    await tester.pumpAndSettle();

    expect(find.text('CAMERA'), findsOneWidget);
    expect(find.text('READ_SMS'), findsNothing);
  });

  testWidgets('保护级别用 tooltip 说明原始位掩码', (tester) async {
    await pump(tester, const ['android.permission.READ_SMS']);

    final chip = find.byWidgetPredicate((widget) =>
        widget is Tooltip &&
        (widget.message ?? '').startsWith('Protection level: Dangerous'));
    expect(chip, findsOneWidget);
    final tooltip = tester.widget<Tooltip>(chip).message!;
    expect(tooltip, contains('0x1'));
  });

  testWidgets('标志位跟着界面语言翻译，不留英文标识符', (tester) async {
    // CAMERA 的原始值是 0x1001：dangerous 位 + instant 标志位。
    await pump(tester, const ['android.permission.CAMERA']);

    final chip = find.byWidgetPredicate((widget) =>
        widget is Tooltip &&
        (widget.message ?? '').startsWith('Protection level: Dangerous'));
    expect(chip, findsOneWidget);
    final tooltip = tester.widget<Tooltip>(chip).message!;
    expect(tooltip, contains('0x1001'));
    expect(tooltip, contains('Instant'));
    expect(tooltip, isNot(contains('instant,')));
  });

  testWidgets('空清单明确说没有，而不是留白', (tester) async {
    await pump(tester, const []);
    expect(find.text('-'), findsOneWidget);
  });
}
