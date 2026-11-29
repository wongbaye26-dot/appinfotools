import 'package:analysis_model/analysis_model.dart';
import 'package:test/test.dart';

void main() {
  test('evidence / baseline / graph / seal 的键稳定', () {
    final evidence = SecurityEvidence(
      id: 'E1',
      source: SecurityEvidenceSource.manifest,
      location: 'AndroidManifest.xml',
      detail: 'debuggable=true',
    );

    final evidenceMap = evidenceJson(evidence);
    expect(evidenceMap['id'], 'E1');
    expect(evidenceMap['source'], 'manifest');
    expect(evidenceMap['location'], 'AndroidManifest.xml');
    expect(evidenceMap['detail'], 'debuggable=true');

    final graph = const LoadGraph(
      nodes: [
        LoadNode(
          id: 'n1',
          kind: LoadNodeKind.dex,
          resolvedPath: 'classes.dex',
          presentInPackage: true,
        ),
      ],
    );
    final graphJson = loadGraphJson(graph);
    expect((graphJson['nodes'] as List).single, {
      'id': 'n1',
      'kind': 'dex',
      'resolvedPath': 'classes.dex',
      'presentInPackage': true,
    });
    expect(graphJson['complete'], isTrue);

    final seal = const SealCheck(
      scheme: 'apk.v2.content',
      state: SealState.verified,
      entriesChecked: 3,
      entriesTotal: 3,
    );
    final sealMap = sealJson(seal);
    expect(sealMap['scheme'], 'apk.v2.content');
    expect(sealMap['state'], 'verified');
    expect(sealMap['signatureVerified'], isFalse);

    final baseline = BaselineMatch(
      status: BaselineStatus.match,
      dbVersion: '2026.11',
      entryId: 'b1',
      packageId: 'com.example',
      expectedFingerprintPrefixes: const ['abc'],
      actualFingerprintPrefixes: const ['abc'],
    );
    expect(baselineJson(baseline)['dbVersion'], '2026.11');
  });

  test('findings 同时给文本与稳定 code', () {
    final json = findingsJson(
      SecurityAnalysisResult(
        engineVersion: 'e1',
        rulesVersion: 'r1',
        findings: [
          SecurityFinding(
            ruleId: 'R1',
            platform: SecurityPlatform.android,
            category: SecurityCategory.configuration,
            severity: SecuritySeverity.p1,
            confidence: SecurityConfidence.confirmed,
            finding: 'Sensitive permission',
            evidence: const [],
            recommendation: 'Drop it',
            messageCode: 'perm.sensitive',
          ),
        ],
      ),
    );
    expect(json, hasLength(1));
    expect(json.single['ruleId'], 'R1');
    expect(json.single['severity'], 'p1');
    expect(json.single['finding'], 'Sensitive permission');
    expect(json.single['messageCode'], 'perm.sensitive');
    expect(json.single['evidence'], isEmpty);
  });

  test('没做分析时 hasGaps 为 true（「没查」不等于「没缺口」）', () {
    final json = coverageJson(null);
    expect(json['hasGaps'], isTrue);
    expect(json['entries'], isEmpty);
  });
}
