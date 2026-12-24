// 加固包范围横幅：安全页顶部必须在结论之前告诉读者
// 「这个包被加固过，以下结论的覆盖率很低」。
//
// 加固包上规则集体沉默，「没报」最容易被读成「没问题」—— 这条提示由
// `AnalysisReport.hardeningBanner` 统一产出，安全页横幅、Markdown 与 HTML
// 三处共用同一段文案与同一判据（只看 `ANDROID-PACKER`，不看弱加固线索）。

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/apkparser/apk_info.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/pages/info_page.dart';
import 'package:apk_info_tool/providers/info_page_provider.dart';
import 'package:apk_info_tool/widgets/security_notice_banner.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

SecurityFinding _packer() => const SecurityFinding(
      ruleId: 'ANDROID-PACKER',
      platform: SecurityPlatform.android,
      category: SecurityCategory.other,
      severity: SecuritySeverity.info,
      confidence: SecurityConfidence.suspected,
      finding: 'RAW-PACKER',
      evidence: [],
      recommendation: 'RAW-PACKER-REC',
      messageCode: 'android.packer',
      messageArgs: {
        'names': ['360加固'],
      },
    );

Future<void> _pump(WidgetTester tester, List<SecurityFinding> findings) async {
  // 详情页是长列表：视口够高，安全卡片才会被真正构建出来。
  tester.view.physicalSize = const Size(1200, 12000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final info = ApkInfo()
    ..packageName = 'com.example'
    ..label = '示例'
    ..manifestSource = FieldSource.builtinParser;
  if (findings.isNotEmpty) {
    info.securityResult = SecurityAnalysisResult(
      engineVersion: 'e',
      rulesVersion: 'r',
      findings: findings,
    );
  }

  final container = ProviderContainer();
  addTearDown(container.dispose);
  container.read(currentFileStateProvider.notifier).update(
        FileState(filePath: '/tmp/Example.apk', fileSize: 1024, apkInfo: info),
      );
  container.read(currentApkInfoProvider.notifier).update(info);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: TranslationProvider(
        // 与真实树一致：`APKInfoPage` 在 `HomePage` 的 Scaffold 里。
        child: const MaterialApp(home: Scaffold(body: APKInfoPage())),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('检测到加固包时安全页挂范围横幅，文案带壳名', (tester) async {
    await _pump(tester, [_packer()]);
    expect(tester.takeException(), isNull);

    final banners = tester
        .widgetList<SecurityNoticeBanner>(find.byType(SecurityNoticeBanner))
        .toList();
    expect(banners, hasLength(1));
    expect(banners.single.title, t.security.packer_banner_title);
    expect(banners.single.body, contains('360加固'));
    expect(banners.single.body, isNot(contains('{names}')));
    expect(find.text(t.security.packer_banner_title), findsOneWidget);
  });

  testWidgets('普通包不挂加固横幅（不制造假警告）', (tester) async {
    await _pump(tester, []);
    expect(tester.takeException(), isNull);
    expect(find.byType(SecurityNoticeBanner), findsNothing);
    expect(find.text(t.security.packer_banner_title), findsNothing);
  });

  testWidgets('只有 ANDROID-PACKER 才触发横幅：其它发现（含元信息）不触发', (tester) async {
    await _pump(tester, [
      const SecurityFinding(
        ruleId: 'ANDROID-SCAN-COVERAGE',
        platform: SecurityPlatform.android,
        category: SecurityCategory.other,
        severity: SecuritySeverity.info,
        confidence: SecurityConfidence.confirmed,
        finding: 'RAW-META',
        evidence: [],
        recommendation: 'RAW-META-REC',
        isMeta: true,
      ),
    ]);
    expect(tester.takeException(), isNull);
    expect(find.byType(SecurityNoticeBanner), findsNothing);
  });
}
