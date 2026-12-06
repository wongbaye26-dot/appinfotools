import 'package:ai_analysis/ai_analysis.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/widgets/ai_report_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

AiAnalysisResult _result() => AiAnalysisResult(
      metadata: AiAnalysisMetadata(
        packageId: 'com.example.demo',
        platform: 'android',
        engineVersion: '1.0.0',
        rulesVersion: '1',
        provider: 'DeepSeek',
        model: 'deepseek-chat',
        generatedAt: DateTime.utc(2026, 11, 30),
      ),
      coverage: const [AiCoverageDimension('dynamic', 'missing')],
      families: const [
        AiFamilyAssessment(
          id: 'secrets_exposure',
          status: 'suspected',
          severity: 'HIGH',
          confidence: 'MEDIUM',
          rationale: 'A token-like string appears in assets/config.json.',
          evidenceIds: ['ev_secret_1'],
          gaps: ['no server-side validation evidence'],
        ),
      ],
      overall: const AiAnalysisOverall(
        status: 'suspected',
        summary: 'One credential-like value; cannot confirm validity.',
        limitations: ['Static analysis only.'],
      ),
    );

void main() {
  testWidgets('渲染总体结论、族、证据引用与缺口', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: SingleChildScrollView(child: AiReportView(result: _result()))),
    ));
    expect(find.text(t.ai.overall), findsOneWidget);
    expect(find.text(aiFamilyLabel('secrets_exposure')), findsOneWidget);
    expect(find.text('ev_secret_1'), findsOneWidget);
    expect(
      find.textContaining('assets/config.json'),
      findsOneWidget,
    );
    expect(find.textContaining(t.ai.coverage_title), findsOneWidget);
  });

  testWidgets('拒绝结果不展示族结论，而是说明拒绝', (tester) async {
    final refused = AiAnalysisResult(
      metadata: AiAnalysisMetadata(
        packageId: 'x',
        platform: 'android',
        engineVersion: '1',
        rulesVersion: '1',
        provider: 'p',
        model: 'm',
        generatedAt: DateTime.utc(2026, 11, 30),
      ),
      coverage: const [],
      families: const [],
      overall: const AiAnalysisOverall(status: 'unknown', summary: ''),
      refusal: const AiAnalysisRefusal(
        code: 'evidence_insufficient',
        reasons: ['no_evidence'],
      ),
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AiReportView(result: refused)),
    ));
    expect(find.text(t.ai.refused), findsOneWidget);
    expect(find.textContaining('no_evidence'), findsOneWidget);
  });
}
