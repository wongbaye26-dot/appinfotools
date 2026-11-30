import 'dart:convert';

import 'package:ai_analysis/ai_analysis.dart';
import 'package:ai_evidence/ai_evidence.dart';
import 'package:ai_provider/ai_provider.dart';
import 'package:analysis_model/analysis_model.dart';
import 'package:test/test.dart';

SecurityFinding _finding(String ruleId, List<SecurityEvidence> evidence) =>
    SecurityFinding(
      ruleId: ruleId,
      platform: SecurityPlatform.android,
      category: SecurityCategory.dataExfiltration,
      severity: SecuritySeverity.p1,
      confidence: SecurityConfidence.suspected,
      finding: 'finding',
      evidence: evidence,
      recommendation: 'review',
    );

EvidencePackage _package({
  int items = 1,
  int payloadChars = 60,
  bool withEvidence = true,
  List<String> failedDims = const [],
}) {
  final findings = withEvidence
      ? [
          for (var i = 0; i < items; i++)
            _finding('R$i', [
              SecurityEvidence(
                id: 'ev_$i',
                source: SecurityEvidenceSource.dexString,
                location: 'classes.dex',
                detail: 'x' * payloadChars,
              ),
            ]),
        ]
      : <SecurityFinding>[];
  return const EvidencePackageBuilder(maxBatchTokens: 4000).build(
    artifactId: 'sha256-abc',
    platform: 'android',
    coverage: AnalysisCoverage(entries: [
      const CoverageEntry(
          id: 'android.manifest', status: CoverageStatus.covered),
      for (final id in failedDims)
        CoverageEntry(id: id, status: CoverageStatus.failed),
    ]),
    security: SecurityAnalysisResult(
      engineVersion: '1.0.0',
      rulesVersion: '1',
      findings: findings,
    ),
  );
}

EvidencePackage _batchedPackage() =>
    const EvidencePackageBuilder(maxBatchTokens: 120).build(
      artifactId: 'sha256-abc',
      platform: 'android',
      coverage: AnalysisCoverage(entries: [
        const CoverageEntry(
            id: 'android.manifest', status: CoverageStatus.covered),
      ]),
      security: SecurityAnalysisResult(
        engineVersion: '1.0.0',
        rulesVersion: '1',
        findings: [
          for (var i = 0; i < 4; i++)
            _finding('R$i', [
              SecurityEvidence(
                id: 'ev_$i',
                source: SecurityEvidenceSource.dexString,
                location: 'classes.dex',
                detail: 'x' * 200,
              ),
            ]),
        ],
      ),
    );

class _FakeProvider implements AiProvider {
  _FakeProvider(this.responses);

  final List<Object> responses;
  final List<AiRequest> requests = [];

  @override
  String get name => 'fake';

  @override
  String get model => 'fake-1';

  @override
  Future<AiResponse> complete(AiRequest request,
      {AiCancellationToken? cancel}) async {
    requests.add(request);
    final next = responses.removeAt(0);
    if (next is AiException) throw next;
    final json = next as Map<String, Object?>;
    return AiResponse(
      text: jsonEncode(json),
      latency: Duration.zero,
      json: json,
      usage: const AiUsage(promptTokens: 10, completionTokens: 5),
    );
  }
}

Map<String, Object?> _family({
  String id = 'permission_exposure',
  String status = 'confirmed',
  String severity = 'HIGH',
  String confidence = 'HIGH',
  List<String> evidenceIds = const ['ev_0'],
  String rationale = 'Declared permission with matching evidence.',
}) =>
    {
      'id': id,
      'status': status,
      'severity': severity,
      'confidence': confidence,
      'evidenceIds': evidenceIds,
      'rationale': rationale,
      'gaps': <String>[],
    };

void main() {
  test('证据不足时不调用模型，直接拒绝', () async {
    final provider = _FakeProvider([]);
    final result =
        await AiAnalysisOrchestrator(provider: _FakeProvider([])).analyze(
      package: _package(withEvidence: false),
      engineVersion: '1.0.0',
      rulesVersion: '1',
    );
    expect(provider.requests, isEmpty);
    expect(result.refused, isTrue);
    expect(result.refusal!.code, 'evidence_insufficient');
    expect(result.overall.status, 'unknown');
    expect(result.toJson()['schemaVersion'], 'ai-report-1');
  });

  test('单批成功：引用保留、元数据与计数正确', () async {
    final provider = _FakeProvider([
      {
        'families': [_family()]
      },
    ]);
    final result = await AiAnalysisOrchestrator(provider: provider).analyze(
      package: _package(),
      engineVersion: '1.0.0',
      rulesVersion: '1',
    );
    expect(result.refused, isFalse);
    expect(result.families.single.evidenceIds, ['ev_0']);
    expect(result.metadata.provider, 'fake');
    expect(result.metadata.model, 'fake-1');
    expect(result.metadata.packageId, startsWith('evpkg_'));
    expect(result.batchesSucceeded, 1);
    expect(result.promptTokens, 10);
    final system = provider.requests.single.messages.first;
    expect(system.role, AiRole.system);
    expect(system.content, contains('Never label the app malware'));
  });

  test('伪造证据 ID 让整批作废', () async {
    final provider = _FakeProvider([
      {
        'families': [
          _family(evidenceIds: ['ev_does_not_exist'])
        ]
      },
    ]);
    await expectLater(
      AiAnalysisOrchestrator(provider: provider).analyze(
        package: _package(),
        engineVersion: '1.0.0',
        rulesVersion: '1',
      ),
      throwsA(
        isA<AiAnalysisException>()
            .having((e) => e.code, 'code', 'evidence_violation')
            .having((e) => e.problems.join(), 'problems',
                contains('evidence_not_in_batch')),
      ),
    );
  });

  test('非法枚举值是契约错误', () async {
    final provider = _FakeProvider([
      {
        'families': [_family(severity: 'SEVERE')]
      },
    ]);
    await expectLater(
      AiAnalysisOrchestrator(provider: provider).analyze(
        package: _package(),
        engineVersion: '1.0.0',
        rulesVersion: '1',
      ),
      throwsA(isA<AiAnalysisException>()
          .having((e) => e.code, 'code', 'model_output_invalid')),
    );
  });

  test('禁用定性用词被拒绝', () async {
    final provider = _FakeProvider([
      {
        'families': [_family(rationale: 'This looks like malware behaviour.')]
      },
    ]);
    await expectLater(
      AiAnalysisOrchestrator(provider: provider).analyze(
        package: _package(),
        engineVersion: '1.0.0',
        rulesVersion: '1',
      ),
      throwsA(isA<AiAnalysisException>()
          .having((e) => e.code, 'code', 'policy_violation')),
    );
  });

  test('多批合并：严重度取最高、置信度取最保守、证据并集', () async {
    final package = _batchedPackage();
    expect(package.batches.length, greaterThanOrEqualTo(2));
    // 分批按预算切块，第二、三批的证据 ID 与第一批不同；用批次自己的 ID 断言。
    final firstId = package.batches[0].items.first.id;
    final secondId = package.batches[1].items.first.id;
    final provider = _FakeProvider([
      {
        'families': [
          _family(severity: 'HIGH', confidence: 'HIGH', evidenceIds: [firstId])
        ]
      },
      {
        'families': [
          _family(
              severity: 'CRITICAL',
              confidence: 'MEDIUM',
              evidenceIds: [secondId]),
          _family(
            id: 'secrets_exposure',
            status: 'capability_only',
            severity: 'LOW',
            confidence: 'LOW',
            evidenceIds: [secondId],
          ),
        ]
      },
    ]);
    final result =
        await AiAnalysisOrchestrator(provider: provider, maxBatches: 2).analyze(
      package: package,
      engineVersion: '1.0.0',
      rulesVersion: '1',
    );
    expect(result.families.length, 2);
    final permission =
        result.families.firstWhere((f) => f.id == 'permission_exposure');
    expect(permission.severity, 'CRITICAL');
    expect(permission.confidence, 'MEDIUM');
    expect(permission.evidenceIds, [firstId, secondId]);
  });

  test('单批失败保留其他批次，并记录缺口', () async {
    final package = _batchedPackage();
    final provider = _FakeProvider([
      {
        'families': [_family()]
      },
      AiException(AiErrorKind.network, 'offline'),
    ]);
    final result =
        await AiAnalysisOrchestrator(provider: provider, maxBatches: 2).analyze(
      package: package,
      engineVersion: '1.0.0',
      rulesVersion: '1',
    );
    expect(result.families.single.id, 'permission_exposure');
    expect(result.batchesFailed, 1);
    expect(result.overall.limitations, contains('batch_failed:1'));
  });

  test('覆盖失败维度进入整体限制', () async {
    final provider = _FakeProvider([
      {
        'families': [_family()]
      },
    ]);
    final result = await AiAnalysisOrchestrator(provider: provider).analyze(
      package: _package(failedDims: ['android.dex.strings']),
      engineVersion: '1.0.0',
      rulesVersion: '1',
    );
    expect(result.overall.limitations, contains('coverage_failed'));
    expect(
      result.coverage
          .any((d) => d.id == 'android.dex.strings' && d.status == 'failed'),
      isTrue,
    );
  });

  test('所有批次失败时抛 provider_error', () async {
    final provider = _FakeProvider([
      AiException(AiErrorKind.server, 'boom'),
    ]);
    await expectLater(
      AiAnalysisOrchestrator(provider: provider).analyze(
        package: _package(),
        engineVersion: '1.0.0',
        rulesVersion: '1',
      ),
      throwsA(isA<AiAnalysisException>()
          .having((e) => e.code, 'code', 'provider_error')),
    );
  });
}
