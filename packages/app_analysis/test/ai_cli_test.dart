import 'package:ai_evidence/ai_evidence.dart';
import 'package:analysis_model/analysis_model.dart';
import 'package:app_analysis/src/ai_cli.dart';
import 'package:test/test.dart';

Map<String, dynamic> _baseJson({
  List<Map<String, dynamic>>? findings,
  List<Map<String, dynamic>>? secrets,
  List<Map<String, dynamic>>? clues,
  List<Map<String, dynamic>>? artifacts,
  List<Map<String, dynamic>>? coverage,
}) => {
  'inputArtifact': {
    'fileName': 'demo.apk',
    'sha256': 'abc123',
    'platform': 'android',
  },
  'coverage': {'entries': coverage ?? const []},
  'findings': findings ?? const [],
  'secrets': {'matches': secrets ?? const []},
  'network': {'clues': clues ?? const []},
  'security': {
    'artifacts': {'entries': artifacts ?? const [], 'entriesComplete': true},
  },
  'engineVersions': {'engine': '1.0.0'},
  'rulesVersions': {'security': '2026.11'},
};

void main() {
  test('证据 id 稳定且按来源分类', () {
    final evidence = AiCli.buildEvidence(
      _baseJson(
        findings: [
          {
            'ruleId': 'ANDROID-PERMISSION-INTERNET',
            'title': 'INTERNET',
            'category': 'network',
            'severity': 'info',
            'confidence': 'high',
            'description': 'desc',
          },
        ],
        secrets: [
          {
            'kind': 'aws',
            'path': 'assets/config.json',
            'line': 3,
            'redactedValue': 'AKI****',
            'valueSha256': 'ff00',
          },
        ],
        clues: [
          {'kind': 'domain', 'value': 'example.com', 'context': 'dex'},
        ],
        artifacts: [
          {'path': 'classes.dex'},
        ],
      ),
    );

    expect(evidence.artifactId, 'abc123');
    expect(evidence.platform, 'android');
    final items = evidence.batches.expand((batch) => batch.items).toList();
    expect(
      items.map((item) => item.id),
      containsAll([
        'ev_cli_secret_1',
        'ev_cli_finding_1',
        'ev_cli_network_1',
        'ev_cli_artifacts',
      ]),
    );
    // 密钥只带脱敏值与哈希，明文不应出现在证据里。
    final secret = items.firstWhere((item) => item.id == 'ev_cli_secret_1');
    expect(secret.payload.toString(), isNot(contains('AKIAIOSFODNN7EXAMPLE')));
    expect(secret.level, RedactionLevel.sensitive);
  });

  test('覆盖状态映射：failed 不写成 covered', () {
    final coverage = AiCli.coverageOf(
      _baseJson(
        coverage: [
          {'id': 'android.dex.strings', 'status': 'failed'},
          {'id': 'android.manifest', 'status': 'covered'},
          {'id': 'android.unknown', 'status': 'made_up'},
        ],
      ),
    );
    expect(
      coverage.entry('android.dex.strings')?.status,
      CoverageStatus.failed,
    );
    expect(coverage.entry('android.manifest')?.status, CoverageStatus.covered);
    // 认不出的状态不能猜成 covered。
    expect(coverage.entry('android.unknown'), isNull);
  });

  test('没有证据时拒绝分析而不是编造结论', () {
    final evidence = AiCli.buildEvidence(_baseJson());
    expect(evidence.sufficiency.canAnalyze, isFalse);
    expect(evidence.sufficiency.reasons, contains('no_evidence'));
  });
}
