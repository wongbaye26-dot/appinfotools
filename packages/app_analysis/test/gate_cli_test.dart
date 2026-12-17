import 'package:app_analysis/src/gate_cli.dart';
import 'package:test/test.dart';

Map<String, dynamic> _finding({
  required String ruleId,
  required String severity,
  String? fingerprint,
  String location = 'classes.dex',
}) => {
  'ruleId': ruleId,
  'severity': severity,
  'fingerprint': fingerprint ?? 'fp-$ruleId-$location',
  'evidence': [
    {'location': location, 'detail': 'x'},
  ],
};

Map<String, dynamic> _report(
  List<Map<String, dynamic>> findings, {
  String platform = 'android',
}) => {
  'platform': platform,
  'security': {'findingCount': findings.length, 'findings': findings},
};

void main() {
  group('CliGate 阈值', () {
    test('p1 只命中 p0 / p1，不命中 p2', () {
      final result = CliGate.evaluate(
        _report([
          _finding(ruleId: 'A', severity: 'p0'),
          _finding(ruleId: 'B', severity: 'p1'),
          _finding(ruleId: 'C', severity: 'p2'),
        ]),
        failOn: 'p1',
      );
      expect(result.failed, isTrue);
      expect(result.violations.map((v) => v.ruleId), ['A', 'B']);
    });

    test('p3 不把 unknown 当低风险', () {
      final result = CliGate.evaluate(
        _report([
          _finding(ruleId: 'U', severity: 'unknown'),
          _finding(ruleId: 'I', severity: 'info'),
        ]),
        failOn: 'p3',
      );
      expect(result.failed, isFalse);
    });

    test('any 统计所有发现项（含 info / unknown）', () {
      final result = CliGate.evaluate(
        _report([
          _finding(ruleId: 'U', severity: 'unknown'),
          _finding(ruleId: 'I', severity: 'info'),
        ]),
        failOn: 'any',
      );
      expect(result.failed, isTrue);
      expect(result.violations, hasLength(2));
    });
  });

  group('CliGate 基线', () {
    test('基线里已有的指纹不重复计数', () {
      final baseline = _report([_finding(ruleId: 'A', severity: 'p1')]);
      final current = _report([_finding(ruleId: 'A', severity: 'p1')]);
      final result = CliGate.evaluate(
        current,
        failOn: 'p1',
        baselineJson: baseline,
      );
      expect(result.failed, isFalse);
    });

    test('基线外的新指纹失败', () {
      final baseline = _report([_finding(ruleId: 'A', severity: 'p1')]);
      final current = _report([
        _finding(ruleId: 'A', severity: 'p1'),
        _finding(ruleId: 'B', severity: 'p0'),
      ]);
      final result = CliGate.evaluate(
        current,
        failOn: 'p1',
        baselineJson: baseline,
      );
      expect(result.failed, isTrue);
      expect(result.violations.single.ruleId, 'B');
      expect(result.violations.single.kind, 'new');
    });

    test('同一指纹等级变高算升级', () {
      final baseline = _report([_finding(ruleId: 'A', severity: 'p2')]);
      final current = _report([_finding(ruleId: 'A', severity: 'p0')]);
      final result = CliGate.evaluate(
        current,
        failOn: 'p1',
        baselineJson: baseline,
      );
      expect(result.failed, isTrue);
      expect(result.violations.single.kind, 'escalated');
    });

    test('基线缺少 security.findings 时报格式错误', () {
      expect(
        () => CliGate.baselineRanks({'platform': 'android'}),
        throwsFormatException,
      );
    });
  });

  test('security 缺失视为门禁不可判定，不能当通过', () {
    final result = CliGate.evaluate({
      'platform': 'android',
      'security': null,
    }, failOn: 'p1');
    expect(result.failed, isTrue);
    expect(result.unavailable, isTrue);
  });

  test('旧基线没有 fingerprint 时按 evidence 现场推导', () {
    final legacy = _report([
      {
        'ruleId': 'A',
        'severity': 'p1',
        'evidence': [
          {'location': 'AndroidManifest.xml', 'detail': 'x'},
        ],
      },
    ]);
    final ranks = CliGate.baselineRanks(legacy);
    expect(ranks, hasLength(1));
    expect(ranks.keys.single, startsWith('v1:'));
  });
}
