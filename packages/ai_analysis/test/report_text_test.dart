import 'dart:convert';

import 'package:ai_analysis/ai_analysis.dart';
import 'package:test/test.dart';

AiAnalysisResult _result({bool refused = false}) => AiAnalysisResult(
      metadata: AiAnalysisMetadata(
        packageId: 'abc',
        platform: 'android',
        engineVersion: '1.0.0',
        rulesVersion: '1',
        provider: 'openai',
        model: 'gpt-test',
        generatedAt: DateTime.utc(2026, 11, 30),
      ),
      coverage: const [],
      families: [
        const AiFamilyAssessment(
          id: 'secrets_exposure',
          status: 'suspected',
          severity: 'HIGH',
          confidence: 'MEDIUM',
          rationale: 'Hardcoded key in assets/config.json.',
          evidenceIds: ['ev_cli_secret_1'],
          counterEvidence: 'Key may be a test fixture.',
          gaps: ['rotated?'],
        ),
      ],
      overall: AiAnalysisOverall(
        status: refused ? 'unknown' : 'suspected',
        summary: refused ? '' : 'One secret exposure suspected.',
        limitations: const ['No runtime evidence.'],
      ),
      refusal: refused
          ? const AiAnalysisRefusal(
              code: 'evidence_insufficient',
              reasons: ['no_evidence'],
            )
          : null,
      batchesSucceeded: 1,
    );

void main() {
  test('JSON 与契约键一致，且带执行信息', () {
    final text = AiReportText.json(_result());
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    expect(decoded['schemaVersion'], 'ai-report-1');
    // 执行信息在契约之外，只出现在导出文本里。
    expect(decoded['execution'], isNotNull);
    expect(decoded['execution']['batchesSucceeded'], 1);
  });

  test('Markdown 保留证据 id 与原文，不翻译', () {
    final text = AiReportText.markdown(_result());
    expect(text, contains('### secrets_exposure'));
    expect(text, contains('Evidence: ev_cli_secret_1'));
    expect(text, contains('Counter-evidence: Key may be a test fixture.'));
    expect(text, contains('- Severity: `HIGH`'));
    expect(text, contains('No runtime evidence.'));
    expect(text, contains('Absence of a finding is not proof of safety.'));
  });

  test('拒绝态写明原因，而不是写成「无风险」', () {
    final text = AiReportText.markdown(_result(refused: true));
    expect(text, contains('## Refused'));
    expect(text, contains('evidence_insufficient'));
    expect(text, contains('- no_evidence'));
    expect(text, isNot(contains('no risks found')));
  });
}
