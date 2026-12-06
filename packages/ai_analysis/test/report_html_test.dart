import 'package:ai_analysis/ai_analysis.dart';
import 'package:test/test.dart';

AiAnalysisResult _result({bool refused = false}) => AiAnalysisResult(
      metadata: AiAnalysisMetadata(
        packageId: 'pkg:apk/demo@1.0',
        platform: 'android',
        provider: 'deepseek',
        model: 'deepseek-chat',
        generatedAt: DateTime.utc(2026, 12, 6),
        engineVersion: '1.0.0',
        rulesVersion: '1',
      ),
      coverage: const [
        AiCoverageDimension('manifest', 'covered'),
        AiCoverageDimension('signature', 'partial'),
      ],
      families: const [
        AiFamilyAssessment(
          id: 'crypto_theft',
          status: 'capability_only',
          severity: 'HIGH',
          confidence: 'LOW',
          rationale: '读剪贴板 <script>alert(1)</script>',
          evidenceIds: ['ev_dylib_1'],
          counterEvidence: '没有发现写死的链上地址',
          gaps: ['未解析出数据出口'],
        ),
      ],
      overall: const AiAnalysisOverall(
        status: 'suspected',
        summary: '需要人工复核',
        limitations: ['证据只覆盖静态字符串'],
      ),
      evidence: const [
        AiEvidenceRef(
          id: 'ev_dylib_1',
          kind: 'dylib',
          summary: 'qbkstregiv.dylib · crypto-primitives',
        ),
      ],
      batchesSucceeded: 1,
      refusal: refused
          ? const AiAnalysisRefusal(
              code: 'evidence_insufficient',
              reasons: ['coverage_failed'],
            )
          : null,
    );

void main() {
  test('HTML 转义不可信文本，且不引用外链', () {
    final html = AiReportHtml.render(_result());
    expect(html, contains('&lt;script&gt;alert(1)&lt;/script&gt;'));
    expect(html, isNot(contains('<script>alert(1)</script>')));
    expect(html, isNot(contains('http://')));
    expect(html, isNot(contains('https://')));
  });

  test('渲染风险族、证据摘要与覆盖缺口', () {
    final html = AiReportHtml.render(_result());
    expect(html, contains('crypto_theft'));
    expect(html, contains('ev_dylib_1'));
    expect(html, contains('qbkstregiv.dylib'));
    expect(html, contains('signature'));
    // 已覆盖的维度不进缺口表，避免把「没问题」也列成问题。
    expect(html, isNot(contains('<td class="mono">manifest</td>')));
  });

  test('拒绝结果有独立卡片且标明原因', () {
    final html = AiReportHtml.render(_result(refused: true));
    expect(html, contains('evidence_insufficient'));
    expect(html, contains('coverage_failed'));
  });

  test('主报告附录片段不带 html/style，且同样转义', () {
    final section = AiReportHtml.section(_result());
    expect(section, contains('crypto_theft'));
    expect(section, isNot(contains('<html')));
    expect(section, isNot(contains('<style')));
    expect(section, isNot(contains('<script>alert(1)</script>')));
  });

  test('中文界面只改标签，不改枚举值', () {
    final html = AiReportHtml.render(_result(), language: 'zh-Hans');
    expect(html, contains('AI 安全分析报告'));
    expect(html, contains('仅能力'));
    expect(html, contains('crypto_theft'));
    expect(html, contains('HIGH'));
  });
}
