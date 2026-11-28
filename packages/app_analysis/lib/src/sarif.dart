// SARIF 2.1.0 输出（V3 F09）：把无头分析结果转成 CI 能直接消费的格式。
//
// 只做「发现 → 结果」的映射，不编造行号：静态分析给出的是包内位置
// （如 `classes.dex / androidx/...`），不是源码行，所以 `region` 一律不写，
// 位置放在 `properties.location` 里 —— 写一个假行号会让 CI 里的跳转指向
// 不存在的文件行。

import 'dart:convert';

/// 把 CLI 报告 JSON 转成 SARIF 2.1.0 文档。
class SarifBuilder {
  SarifBuilder._();

  static const String schemaUri =
      'https://json.schemastore.org/sarif-2.1.0.json';

  static String fromReport(
    Map<String, dynamic> report, {
    String toolVersion = '0.1.0',
  }) {
    final file = _map(report['file']);
    final artifactUri = (file['path'] as String?) ?? '';
    final security = _map(report['security']);
    final findings = _list(security['findings']);

    final rules = <String, Map<String, dynamic>>{};
    final results = <Map<String, dynamic>>[];
    for (final item in findings) {
      final finding = _map(item);
      final ruleId = (finding['ruleId'] as String?)?.trim();
      if (ruleId == null || ruleId.isEmpty) continue;
      rules.putIfAbsent(
        ruleId,
        () => {
          'id': ruleId,
          'name': (finding['category'] as String?) ?? 'security',
          'shortDescription': {
            'text': (finding['finding'] as String?) ?? ruleId,
          },
        },
      );
      results.add({
        'ruleId': ruleId,
        'level': _level(finding['severity']),
        'message': {'text': (finding['finding'] as String?) ?? ruleId},
        'locations': [
          {
            'physicalLocation': {
              'artifactLocation': {'uri': artifactUri},
            },
            'logicalLocations': [
              if (_locationOf(finding) case final location?)
                {'fullyQualifiedName': location},
            ],
          },
        ],
        'properties': {
          'appinfotool.severity': finding['severity'] ?? 'info',
          'appinfotool.confidence': finding['confidence'] ?? 'possible',
          'appinfotool.category': finding['category'] ?? 'other',
          if (_locationOf(finding) case final location?) 'location': location,
        },
      });
    }

    final doc = {
      r'$schema': schemaUri,
      'version': '2.1.0',
      'runs': [
        {
          'tool': {
            'driver': {
              'name': 'AppInfoTool',
              'informationUri': 'https://github.com/huanwong/AppInfoTool',
              'version': toolVersion,
              'rules': rules.values.toList(growable: false),
            },
          },
          'invocations': [
            {'executionSuccessful': true, 'endTimeUtc': report['generatedAt']},
          ],
          'artifacts': [
            {
              'location': {'uri': artifactUri},
            },
          ],
          'results': results,
        },
      ],
    };
    return const JsonEncoder.withIndent('  ').convert(doc);
  }

  /// SARIF 只认 error / warning / note / none。
  static String _level(Object? severity) => switch (severity) {
    'critical' || 'high' => 'error',
    'medium' => 'warning',
    'low' || 'info' => 'note',
    _ => 'note',
  };

  static String? _locationOf(Map<String, dynamic> finding) {
    final evidence = _list(finding['evidence']);
    if (evidence.isEmpty) return null;
    final first = _map(evidence.first);
    final location = first['location'] as String?;
    if (location == null || location.isEmpty) return null;
    return location;
  }

  static Map<String, dynamic> _map(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : const {};

  static List<Object?> _list(Object? value) => value is List ? value : const [];
}
