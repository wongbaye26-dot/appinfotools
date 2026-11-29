/// 把 CLI 的 `appinfotool.cli.v1` 结果转换成与 GUI 报告同一 schema 的结构。
///
/// 为什么不是「直接复用 GUI 的报告渲染器」：那一层在 app 包里，依赖 Flutter
/// 的翻译与渲染栈，CLI 不能引。这里只对齐**键名与语义**，并显式列出 CLI
/// 没有产出的 GUI 分节 —— 缺就是缺，不用空数组假装完整。
///
/// **不是**第二套写死的字段：映射只做搬运与改名，判定逻辑仍在
/// `HeadlessAnalyzer` 与 `analysis_model` 里。
library;

/// GUI 报告的 schema 版本。与 `lib/utils/analysis_report.dart` 的
/// `reportSchemaVersion` 必须一致；由 `report_alignment_test` 钉住。
const int guiReportSchemaVersion = 14;

/// CLI 不产出、但 GUI 报告里存在的分节。
const List<String> cliUnavailableSections = [
  'analysisRun',
  'fieldStatus',
  'platformFacts',
  'signatureSummary',
  'network',
  'splitConsistency',
  'diagnostics',
  'engineVersions',
  'rulesVersions',
];

Map<String, dynamic> buildGuiAlignedReport(Map<String, dynamic> cli) {
  final file = (cli['file'] as Map?)?.cast<String, dynamic>() ?? const {};
  final package = (cli['package'] as Map?)?.cast<String, dynamic>() ?? const {};
  final security = (cli['security'] as Map?)?.cast<String, dynamic>();
  final libraries = (cli['libraries'] as Map?)?.cast<String, dynamic>();

  final limitations = <Map<String, dynamic>>[
    for (final item in (cli['limitations'] as List?) ?? const [])
      if (item is Map)
        {
          'code': item['code'],
          if (item['detail'] != null) 'detail': item['detail'],
        }
      else if (item is String)
        {'code': item},
    for (final code in ((security?['limitations'] as List?) ?? const []))
      {'code': code},
  ];

  return {
    'reportSchemaVersion': guiReportSchemaVersion,
    'generatedAt': cli['generatedAt'],
    'inputArtifact': {
      'path': file['path'],
      'size': file['size'],
      'sha256': file['sha256'],
      'platform': cli['platform'],
      if (cli['archiveType'] != null) 'archiveType': cli['archiveType'],
    },
    'application': {
      'packageName': package['name'],
      // CLI 的 APK 路径用 `label`，AAB 路径用 `displayName`；两边都要认。
      'label': package['label'] ?? package['displayName'],
      'versionName': package['versionName'],
      'versionCode': package['versionCode'],
      'minSdk': package['minSdk'],
      'targetSdk': package['targetSdk'],
      if (package['compileSdk'] != null) 'compileSdk': package['compileSdk'],
      if (package['debuggable'] != null) 'debuggable': package['debuggable'],
    },
    'permissions': cli['permissions'] ?? const [],
    'components': cli['components'] ?? const [],
    'findings': security == null ? null : (security['findings'] ?? const []),
    'coverage': security == null
        ? null
        : {
            // 与 GUI 同一判据：有结构化缺口或有 UNKNOWN 条目才算有缺口。
            // 与 `AnalysisCoverage.hasActualGaps` 同一组状态：partial /
            // notCovered / notScanned / failed 都算缺口，covered 与
            // notApplicable 不算。
            'hasGaps': (security['coverage'] as List? ?? const []).any((e) {
              if (e is! Map) return false;
              return const {
                'partial',
                'notCovered',
                'notScanned',
                'failed',
              }.contains(e['status']);
            }),
            'entries': security['coverage'] ?? const [],
          },
    'security': security == null
        ? null
        : {
            'findingCount': security['findingCount'],
            'severityCounts': security['severityCounts'],
            'evidence': const [],
            'artifacts': null,
            'loadGraph': null,
            'seal': null,
            'baseline': null,
          },
    'libraries': libraries,
    'limitations': limitations,
    // CLI 没有产出的分节：显式列出，消费方不必猜「空 = 没有」还是「空 = 没做」。
    'unavailableSections': cliUnavailableSections,
    'producedBy': 'appinfotool-cli',
  };
}
