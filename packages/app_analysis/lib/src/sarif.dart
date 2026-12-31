// SARIF 2.1.0 输出（V3 F09）：把无头分析结果转成 CI 能直接消费的格式。
//
// 只做「发现 → 结果」的映射，不编造行号：静态分析给出的是包内位置
// （如 `classes.dex / androidx/...`），不是源码行，所以 `region` 一律不写，
// 位置放在 `properties.location` 里 —— 写一个假行号会让 CI 里的跳转指向
// 不存在的文件行。
//
// 级别按引擎的严重度枚举映射：p0 / p1 → error、p2 → warning、p3 / info /
// unknown → note（unknown 是「无法确认」，仍要让人看见，所以不映射成 none）。
// 兼容旧输入的 critical / high / medium / low 别名。
//
// 规则级信息（建议、类别）进 reportingDescriptor；结果级信息（指纹、建议、
// 局限、证据来源）进 result 的 properties 与 partialFingerprints，让
// GitHub Code Scanning 里能直接看到修复建议，并让告警跨运行稳定跟踪。

import 'dart:convert';

/// 把 CLI 报告 JSON 转成 SARIF 2.1.0 文档。
class SarifBuilder {
  SarifBuilder._();

  static const String schemaUri =
      'https://json.schemastore.org/sarif-2.1.0.json';

  /// 仓库主页；`tool.driver.informationUri` 指向它。
  static const String repositoryUri =
      'https://github.com/wongbaye26-dot/appinfotools';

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
      final category = _text(finding['category']) ?? 'security';
      final message = _text(finding['finding']) ?? ruleId;
      final recommendation = _text(finding['recommendation']);
      final limitation = _text(finding['limitation']);
      rules.putIfAbsent(
        ruleId,
        () => {
          'id': ruleId,
          'name': category,
          'shortDescription': {'text': message},
          if (recommendation != null) 'help': {'text': recommendation},
          'defaultConfiguration': {'level': _level(finding['severity'])},
          'properties': {
            'appinfotool.category': category,
            'tags': [category],
          },
        },
      );

      final location = _locationOf(finding);
      final evidenceSources = _evidenceSourcesOf(finding);
      final fingerprint = _text(finding['fingerprint']);
      final messageCode = _text(finding['messageCode']);
      final recommendationCode = _text(finding['recommendationCode']);
      final limitationCode = _text(finding['limitationCode']);
      results.add({
        'ruleId': ruleId,
        'level': _level(finding['severity']),
        'message': {'text': message},
        'locations': [
          {
            'physicalLocation': {
              'artifactLocation': {'uri': artifactUri},
            },
            'logicalLocations': [
              if (location != null) {'fullyQualifiedName': location},
            ],
          },
        ],
        if (fingerprint != null)
          'partialFingerprints': {'appinfotoolFinding/v1': fingerprint},
        'properties': {
          'appinfotool.severity': finding['severity'] ?? 'info',
          'appinfotool.confidence': finding['confidence'] ?? 'possible',
          'appinfotool.category': finding['category'] ?? 'other',
          if (recommendation != null)
            'appinfotool.recommendation': recommendation,
          if (limitation != null) 'appinfotool.limitation': limitation,
          if (messageCode != null) 'appinfotool.messageCode': messageCode,
          if (recommendationCode != null)
            'appinfotool.recommendationCode': recommendationCode,
          if (limitationCode != null)
            'appinfotool.limitationCode': limitationCode,
          if (evidenceSources.isNotEmpty)
            'appinfotool.evidenceSources': evidenceSources,
          if (location != null) 'location': location,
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
              'informationUri': repositoryUri,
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
  ///
  /// 引擎的严重度枚举是 `p0..p3 / info / unknown`（见 `SecuritySeverity`）。
  /// 旧实现只认 `critical / high / medium / low`，导致所有真实发现都落到
  /// 默认的 `note`；这里按当前枚举映射并保留旧别名。
  static String _level(Object? severity) => switch (severity) {
    'p0' || 'p1' || 'critical' || 'high' => 'error',
    'p2' || 'medium' => 'warning',
    'p3' || 'low' || 'info' || 'unknown' => 'note',
    _ => 'note',
  };

  static String? _locationOf(Map<String, dynamic> finding) {
    final evidence = _list(finding['evidence']);
    if (evidence.isEmpty) return null;
    final first = _map(evidence.first);
    return _text(first['location']);
  }

  /// 证据来源（`manifest` / `dexString` / …）去重排序；没有时为空列表。
  static List<String> _evidenceSourcesOf(Map<String, dynamic> finding) {
    final sources = <String>{};
    for (final item in _list(finding['evidence'])) {
      final source = _text(_map(item)['source']);
      if (source != null) sources.add(source);
    }
    return sources.toList()..sort();
  }

  /// 去空白后的非空字符串；否则 `null`。
  static String? _text(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static Map<String, dynamic> _map(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : const {};

  static List<Object?> _list(Object? value) => value is List ? value : const [];
}
