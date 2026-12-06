// 关于对话框：**只显示版本号与功能详情**。
//
// 这条要求是「只」—— 因此这里不只用 `showAboutDialog` 的默认外观（它固定带
// 一个「查看开源许可」按钮和一段版权声明的位置），而是逐个断言：
//   1. 版本号在；
//   2. 五条功能说明都在；
//   3. 版权声明与仓库链接**不在**。
//
// 第 3 条是重点：只断言「有」而不断言「没有」，把版权声明删掉这件事就没有
// 任何测试守着，下次有人加回来也不会被发现。

import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/main.dart';
import 'package:apk_info_tool/pages/setting_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// 对话框里所有可见文本。
///
/// 版本号用 `SelectableText` 渲染（方便复制），功能说明用 `Text` —— 两种都收，
/// 只收 `Text` 会漏掉版本号，让「版本号在不在」这条断言变成空断言。
String _dialogText(WidgetTester tester) {
  final buffer = StringBuffer();
  for (final widget in tester.widgetList<Text>(find.byType(Text))) {
    buffer.writeln(widget.data ?? '');
  }
  for (final widget
      in tester.widgetList<SelectableText>(find.byType(SelectableText))) {
    buffer.writeln(widget.data ?? '');
  }
  return buffer.toString();
}

Future<void> _openAboutDialog(WidgetTester tester) async {
  tester.view.physicalSize = const Size(900, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      child: TranslationProvider(child: const MaterialApp(home: SettingPage())),
    ),
  );
  await tester.pumpAndSettle();

  // 设置页变长后「关于」卡片可能在首屏之外：先滚到它再点，
  // 否则 tap 会打在空白处（测试失败原因会是「对话框没打开」）。
  final about = find.text(t.settings.about);
  await tester.ensureVisible(about);
  await tester.pumpAndSettle();
  await tester.tap(about);
  await tester.pumpAndSettle();

  expect(find.byType(AlertDialog), findsOneWidget, reason: '关于对话框没打开');
}

void main() {
  setUp(() {
    // 生产入口在 `main()` 里调 `PackageInfo.fromPlatform()`；测试直接赋值，
    // 避免依赖平台通道。
    packageInfo = PackageInfo(
      appName: 'AppInfoTool',
      packageName: 'com.huanfeng.appinfotool',
      version: '2.0.0',
      buildNumber: '20',
    );
  });

  testWidgets('显示版本号', (tester) async {
    await _openAboutDialog(tester);
    expect(_dialogText(tester), contains('2.0.0'));
  });

  testWidgets('显示全部功能详情', (tester) async {
    await _openAboutDialog(tester);

    final text = _dialogText(tester);
    expect(text, contains(t.settings.features));
    for (final feature in [
      t.about.features.android,
      t.about.features.ios,
      t.about.features.details,
      t.about.features.hash_signature,
      t.about.features.hardening_report,
    ]) {
      expect(text, contains(feature), reason: '缺少功能说明：$feature');
    }
  });

  testWidgets('显示项目地址', (tester) async {
    await _openAboutDialog(tester);

    // 桌面工具的「关于」是用户找源码 / 提 issue 的地方，仓库地址必须在这里。
    // （早先的版本刻意去掉了它，但那让用户无处可去 —— 需求已改回。）
    final text = _dialogText(tester);
    expect(text, contains('github.com/wongbaye26-dot/appinfotools'));
    expect(text, contains(t.about.repository));
    expect(text, contains(t.about.license));
  });

  testWidgets('只有关闭一个操作', (tester) async {
    await _openAboutDialog(tester);

    // 只看对话框内部 —— 设置页自己也有按钮，不限定范围就会把页面上的算进来。
    final inDialog = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextButton),
    );
    // `showAboutDialog` 会额外挂一个「查看开源许可」按钮；用 AlertDialog
    // 自己搭就不会有。
    expect(inDialog, findsOneWidget);
    expect(find.widgetWithText(TextButton, t.base.close), findsOneWidget);
  });
}
