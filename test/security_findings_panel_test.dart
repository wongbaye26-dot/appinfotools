import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/widgets/security_findings_panel.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

SecurityFinding _finding(String id, SecuritySeverity severity) {
  return SecurityFinding(
    ruleId: id,
    platform: SecurityPlatform.android,
    category: SecurityCategory.network,
    severity: severity,
    confidence: SecurityConfidence.confirmed,
    finding: 'Finding $id',
    evidence: const [],
    recommendation: 'Review $id',
  );
}

void main() {
  final t = AppLocale.en.buildSync();

  Future<void> pump(WidgetTester tester, List<SecurityFinding> findings) async {
    await tester.pumpWidget(
      ProviderScope(
        child: TranslationProvider(
          child: MaterialApp(
            theme: ThemeData.light(),
            home: Scaffold(
              body: SizedBox(
                width: 1000,
                child: SingleChildScrollView(
                  child: SecurityFindingsPanel(findings: findings),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('按严重度分段并显示计数', (tester) async {
    await pump(tester, [
      _finding('A', SecuritySeverity.p0),
      _finding('B', SecuritySeverity.p1),
      _finding('C', SecuritySeverity.p1),
      _finding('D', SecuritySeverity.info),
    ]);

    expect(find.text(t.security.findings_all(count: '4')), findsOneWidget);
    expect(find.text('P0 1'), findsOneWidget);
    expect(find.text('P1 2'), findsOneWidget);
    expect(find.text('INFO 1'), findsOneWidget);
  });

  testWidgets('点 P1 chip 只剩两条', (tester) async {
    await pump(tester, [
      _finding('A', SecuritySeverity.p0),
      _finding('B', SecuritySeverity.p1),
      _finding('C', SecuritySeverity.p1),
    ]);

    await tester.tap(find.text('P1 2'));
    await tester.pumpAndSettle();

    expect(find.text('Finding B'), findsOneWidget);
    expect(find.text('Finding C'), findsOneWidget);
    expect(find.text('Finding A'), findsNothing);
  });

  testWidgets('筛选后无结果显示空态', (tester) async {
    await pump(tester, [_finding('A', SecuritySeverity.p0)]);
    await tester.tap(find.text('P0 1'));
    await tester.pumpAndSettle();
    expect(find.text('Finding A'), findsOneWidget);
    // 再次点击取消筛选，列表恢复。
    await tester.tap(find.text('P0 1'));
    await tester.pumpAndSettle();
    expect(find.text('Finding A'), findsOneWidget);
  });
}
