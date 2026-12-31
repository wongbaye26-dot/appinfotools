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

  test('严重度按引擎枚举 p0..p3 / info / unknown 映射级别', () {
    final sarif = SarifBuilder.fromReport(
      _report([
        {'ruleId': 'R0', 'severity': 'p0', 'finding': 'x'},
        {'ruleId': 'R1', 'severity': 'p1', 'finding': 'x'},
        {'ruleId': 'R2', 'severity': 'p2', 'finding': 'x'},
        {'ruleId': 'R3', 'severity': 'p3', 'finding': 'x'},
        {'ruleId': 'RI', 'severity': 'info', 'finding': 'x'},
        {'ruleId': 'RU', 'severity': 'unknown', 'finding': 'x'},
      ]),
    );
    final run = (jsonDecode(sarif) as Map<String, dynamic>)['runs'][0] as Map;
    final levels = (run['results'] as List)
        .map((r) => (r as Map)['level'])
        .toList();
    // unknown 是「无法确认」，仍要让人看见，不映射成 none。
    expect(levels, ['error', 'error', 'warning', 'note', 'note', 'note']);
  });

  test('informationUri 指向当前仓库，不是旧地址', () {
    final sarif = SarifBuilder.fromReport(_report([]));
    final driver =
        ((jsonDecode(sarif) as Map<String, dynamic>)['runs'][0]
                as Map)['tool']['driver']
            as Map;
    expect(
      driver['informationUri'],
      'https://github.com/wongbaye26-dot/appinfotools',
    );
    expect(sarif, isNot(contains('huanwong')));
  });

  test('规则带建议与默认级别；结果带指纹、建议、局限、编码与证据来源', () {
    final sarif = SarifBuilder.fromReport(
      _report([
        {
          'ruleId': 'ANDROID-NETWORK-ENDPOINTS',
          'severity': 'p2',
          'category': 'network',
          'confidence': 'confirmed',
          'finding': 'Hardcoded endpoint found',
          'recommendation': 'Move endpoints to configuration.',
          'limitation': 'Static string extraction only.',
          'messageCode': 'ANDROID-NETWORK-ENDPOINTS',
          'recommendationCode': 'ANDROID-NETWORK-ENDPOINTS.rec',
          'limitationCode': 'ANDROID-NETWORK-ENDPOINTS.lim',
          'fingerprint': 'abc123',
          'evidence': [
            {'source': 'dexString', 'location': 'classes.dex / strings'},
            {'source': 'manifest', 'location': 'AndroidManifest.xml'},
            {'source': 'dexString', 'location': 'classes2.dex / strings'},
          ],
        },
      ]),
    );
    final run = (jsonDecode(sarif) as Map<String, dynamic>)['runs'][0] as Map;
    final rule = (run['tool']['driver']['rules'] as List).single as Map;
    expect(rule['help'], {'text': 'Move endpoints to configuration.'});
    expect(rule['defaultConfiguration'], {'level': 'warning'});
    expect(rule['properties']['tags'], ['network']);

    final result = (run['results'] as List).single as Map;
    expect(result['level'], 'warning');
    expect(result['partialFingerprints'], {'appinfotoolFinding/v1': 'abc123'});
    final props = result['properties'] as Map;
    expect(
      props['appinfotool.recommendation'],
      'Move endpoints to configuration.',
    );
    expect(props['appinfotool.limitation'], 'Static string extraction only.');
    expect(props['appinfotool.messageCode'], 'ANDROID-NETWORK-ENDPOINTS');
    expect(
      props['appinfotool.recommendationCode'],
      'ANDROID-NETWORK-ENDPOINTS.rec',
    );
    expect(
      props['appinfotool.limitationCode'],
      'ANDROID-NETWORK-ENDPOINTS.lim',
    );
    // 去重 + 排序。
    expect(props['appinfotool.evidenceSources'], ['dexString', 'manifest']);
    expect(props['location'], 'classes.dex / strings');
  });

  test('缺建议 / 局限 / 指纹 / 证据来源时不写空字段', () {
    final sarif = SarifBuilder.fromReport(
      _report([
        {'ruleId': 'R', 'severity': 'p3', 'finding': 'plain'},
      ]),
    );
    final run = (jsonDecode(sarif) as Map<String, dynamic>)['runs'][0] as Map;
    final rule = (run['tool']['driver']['rules'] as List).single as Map;
    expect(rule.containsKey('help'), isFalse);
    final result = (run['results'] as List).single as Map;
    expect(result.containsKey('partialFingerprints'), isFalse);
    final props = result['properties'] as Map;
    expect(props.containsKey('appinfotool.recommendation'), isFalse);
    expect(props.containsKey('appinfotool.limitation'), isFalse);
    expect(props.containsKey('appinfotool.evidenceSources'), isFalse);
    expect(props.containsKey('appinfotool.messageCode'), isFalse);
  });
}
