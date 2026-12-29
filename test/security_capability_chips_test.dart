// 安全页总览卡的能力聚合 chip：同一能力被多条规则提到时合并成一项，
// 与 Markdown / HTML 共用 `aggregateCapabilities`（`capability_aggregation.dart`）。

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/apkparser/apk_info.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/pages/info_page.dart';
import 'package:apk_info_tool/providers/info_page_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

SecurityFinding _permission(String name, SecuritySeverity severity) =>
    SecurityFinding(
      ruleId: 'ANDROID-PERMISSION-$name',
      platform: SecurityPlatform.android,
      category: SecurityCategory.photoAccess,
      severity: severity,
      confidence: SecurityConfidence.confirmed,
      finding: 'RAW-$name',
      evidence: const [],
      recommendation: 'RAW-REC',
    );

Future<void> _pump(WidgetTester tester, List<SecurityFinding> findings) async {
  tester.view.physicalSize = const Size(1200, 12000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final info = ApkInfo()
    ..packageName = 'com.example'
    ..label = '示例'
    ..manifestSource = FieldSource.builtinParser
    ..securityResult = SecurityAnalysisResult(
      engineVersion: 'e',
      rulesVersion: 'r',
      findings: findings,
    );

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
        child: const MaterialApp(home: Scaffold(body: APKInfoPage())),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('多项能力时总览卡显示能力聚合 chip（能力名 + 最高等级）', (tester) async {
    await _pump(tester, [
      _permission('CAMERA', SecuritySeverity.info),
      _permission('RECORD_AUDIO', SecuritySeverity.p2),
      _permission('READ_CONTACTS', SecuritySeverity.p2),
    ]);
    expect(tester.takeException(), isNull);

    expect(find.text(t.security.capability_aggregate_title), findsOneWidget);
    expect(find.text(t.security.capabilities.camera), findsOneWidget);
    expect(find.text(t.security.capabilities.microphone), findsOneWidget);
    expect(find.text(t.security.capabilities.contacts), findsOneWidget);
    // 每项能力旁标最高等级：相机只有 INFO，麦克风 / 通讯录是 P2。
    expect(find.text('P2'), findsWidgets);
    expect(find.text('INFO'), findsWidgets);
  });

  testWidgets('只有一项能力时不显示能力聚合（归并没有信息量）', (tester) async {
    await _pump(tester, [_permission('CAMERA', SecuritySeverity.info)]);
    expect(tester.takeException(), isNull);

    expect(find.text(t.security.capability_aggregate_title), findsNothing);
    expect(find.text(t.security.capabilities.camera), findsNothing);
  });
}
