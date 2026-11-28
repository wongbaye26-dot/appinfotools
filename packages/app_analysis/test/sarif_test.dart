import 'dart:convert';

import 'package:app_analysis/app_analysis.dart';
import 'package:test/test.dart';

Map<String, dynamic> _report(List<Map<String, dynamic>> findings) => {
  'schema': 'appinfotool.cli.v1',
  'generatedAt': '2026-11-28T00:00:00.000Z',
  'file': {'path': '/tmp/demo.apk'},
  'security': {'findings': findings},
};

void main() {
  test('把发现映射为 SARIF 结果，级别按严重度', () {
    final sarif = SarifBuilder.fromReport(
      _report([
        {
          'ruleId': 'R-HIGH',
          'severity': 'high',
          'category': 'network',
          'confidence': 'confirmed',
          'finding': 'High risk thing',
          'evidence': [
            {'location': 'AndroidManifest.xml / manifest'},
          ],
        },
        {'ruleId': 'R-MED', 'severity': 'medium', 'finding': 'Medium thing'},
        {'ruleId': 'R-INFO', 'severity': 'info', 'finding': 'Info thing'},
      ]),
    );
    final map = jsonDecode(sarif) as Map<String, dynamic>;
    expect(map['version'], '2.1.0');
    final run = (map['runs'] as List).single as Map<String, dynamic>;
    final results = run['results'] as List;
    expect(results, hasLength(3));
    expect(results[0]['level'], 'error');
    expect(results[1]['level'], 'warning');
    expect(results[2]['level'], 'note');
    final location = results[0]['locations'][0]['physicalLocation'];
    expect(location['artifactLocation']['uri'], '/tmp/demo.apk');
    expect(run['tool']['driver']['rules'], hasLength(3));
  });

  test('缺 ruleId 的条目被跳过；没有证据时不编造 logicalLocation', () {
    final sarif = SarifBuilder.fromReport(
      _report([
        {'severity': 'high', 'finding': 'anonymous'},
        {'ruleId': 'R', 'severity': 'low', 'finding': 'ok'},
      ]),
    );
    final run = (jsonDecode(sarif) as Map<String, dynamic>)['runs'][0] as Map;
    expect((run['results'] as List), hasLength(1));
    final result = (run['results'] as List).single as Map<String, dynamic>;
    expect(result['locations'][0]['logicalLocations'], isEmpty);
  });

  test('同一 ruleId 只生成一条 rule 描述', () {
    final sarif = SarifBuilder.fromReport(
      _report([
        {'ruleId': 'R', 'severity': 'low', 'finding': 'a'},
        {'ruleId': 'R', 'severity': 'low', 'finding': 'b'},
      ]),
    );
    final run = (jsonDecode(sarif) as Map<String, dynamic>)['runs'][0] as Map;
    expect((run['tool']['driver']['rules'] as List), hasLength(1));
    expect((run['results'] as List), hasLength(2));
  });
}
