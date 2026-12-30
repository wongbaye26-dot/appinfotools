/// 把 CLI 的 `appinfotool.cli.v1` 结果转换成与 GUI 报告同一 schema 的结构。
///
/// 为什么不是「直接复用 GUI 的报告渲染器」：那一层在 app 包里，依赖 Flutter
/// 的翻译与渲染栈，CLI 不能引。这里只对齐**键名与语义**，并显式列出 CLI
/// 没有产出的 GUI 分节 —— 缺就是缺，不用空数组假装完整。
///
/// **不是**第二套写死的字段：映射只做搬运与改名，判定逻辑仍在
/// `HeadlessAnalyzer` 与 `analysis_model` 里。
library;

import 'package:analysis_model/analysis_model.dart';

/// GUI 报告的 schema 版本。两边共用 [ReportSchema.version]，不再各写一份。
const int guiReportSchemaVersion = ReportSchema.version;

/// CLI 不产出、但 GUI 报告里存在的分节（清单也共用）。
final Set<String> cliUnavailableSections = ReportSchema.cliUnavailableSections;

String? _fileNameOf(Object? path) {
  if (path is! String || path.isEmpty) return null;
  final index = path.lastIndexOf(RegExp(r'[/\\]'));
  return index == -1 ? path : path.substring(index + 1);
}

Map<String, dynamic> buildGuiAlignedReport(Map<String, dynamic> cli) {
  final file = (cli['file'] as Map?)?.cast<String, dynamic>() ?? const {};
  final package = (cli['package'] as Map?)?.cast<String, dynamic>() ?? const {};
  final security = (cli['security'] as Map?)?.cast<String, dynamic>();
  final libraries = (cli['libraries'] as Map?)?.cast<String, dynamic>();

  // 包内清单组件（含许可证声明）→ GUI 报告的 sbom 分节形状。
  final sbomComponents = <Map<String, dynamic>>[];
  if (cli['packages'] is List) {
    for (final raw in cli['packages'] as List) {
      if (raw is! Map) continue;
      final id = raw['id'];
      final name = raw['name'];
      if (id is! String || name is! String) continue;
      final licenses = [
        for (final license in (raw['licenses'] as List?) ?? const [])
          if (license is String && license.trim().isNotEmpty) license.trim(),
      ];
      sbomComponents.add({
        'id': id,
        'name': name,
        'version': raw['version'],
        'ecosystem': raw['ecosystem'],
        'platform': raw['platform'],
        'purl': raw['purl'],
        if (licenses.isNotEmpty) 'licenses': licenses,
      });
    }
  }

  final limitations = <Map<String, dynamic>>[
    for (final item in (cli['limitations'] as List?) ?? const [])
      if (item is Map)
        {
          'code': item['code'],
          // v15：统一用 `text`。CLI 旧输入里的 `detail` 仍接受，改写成 `text`，
          // 否则两端形状对照会报「CLI 多出 detail」。
          if (item['detail'] != null)
            'text': item['detail']
          else if (item['text'] != null)
            'text': item['text'],
        }
      else if (item is String)
        {'code': item, 'text': item},
    for (final code in ((security?['limitations'] as List?) ?? const []))
      {'code': code},
    // 本次没做安全审计（例如 AAB）：照 GUI 的 `report.security_not_analyzed`
    // 局限补一条，别让「没查」在报告里读成「没有」。
    if (security == null)
      {
        'code': 'report.security_not_analyzed',
        'text': 'Security audit was not performed for this package.',
      },
  ];

  return {
    'reportSchemaVersion': guiReportSchemaVersion,
    // 离线漏洞匹配：CLI 只有传了 --vuln 才有这块；没有就不写，
    // 契约里它是可选的整块键。
    if (cli['vulnerabilities'] case final vulnerabilities?)
      'vulnerabilities': vulnerabilities,
    'generatedAt': cli['generatedAt'],
    // 与 GUI 同名同义：`fileName`/`sizeBytes`/`sha256`。此前这里叫
    // `size`/没有文件名，消费方按 GUI 文档读会拿到 null —— 形状对照测试发现的。
    'inputArtifact': {
      'fileName': _fileNameOf(file['path']),
      'sizeBytes': file['size'],
      'sha256': file['sha256'],
      // CLI 额外信息：GUI 的 inputArtifact 没有这两项，但它们能帮脚本定位文件。
      'path': file['path'],
      'platform': cli['platform'],
      if (cli['archiveType'] != null) 'archiveType': cli['archiveType'],
    },
    // 键名对齐 GUI：`appName`/`packageId`/`version`/`buildNumber`。此前用的是
    // `label`/`packageName`/`versionName`/`versionCode`，按 GUI 文档读会拿到 null。
    'application': {
      'platform': cli['platform'],
      'appName': package['label'] ?? package['displayName'],
      'packageId': package['name'],
      'version': package['versionName'],
      'buildNumber': package['versionCode']?.toString(),
      // CLI 额外：SDK 范围与编译开关，GUI 放在 platformFacts/概览里。
      'minSdk': package['minSdk'],
      'targetSdk': package['targetSdk'],
      if (package['compileSdk'] != null) 'compileSdk': package['compileSdk'],
      if (package['debuggable'] != null) 'debuggable': package['debuggable'],
    },
    'permissions': cli['permissions'] ?? const [],
    'components': cli['components'] ?? const [],
    // v16 契约里 `findings` 是数组、`coverage` 是对象（都不允许 null）：
    // 没做安全审计时给空数组与 `hasGaps: true`（与 GUI 的 `findingsJson(null)` /
    // `coverageJson(null)` 同语义：没查 ≠ 没缺口）。
    'findings': security == null
        ? const <Object>[]
        : (security['findings'] ?? const []),
    'coverage': security == null
        ? const {'hasGaps': true, 'entries': <Object>[]}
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
    'libraries': _alignedLibraries(libraries),
    'sbom': {
      'componentCount': sbomComponents.length,
      'components': sbomComponents,
    },
    'limitations': limitations,
    // secrets 与 findings 一样属于「有才写」：缺失表示没扫，不是空数组。
    // CLI 的 `secrets` 是 `{scanner, scannedEntries, matches: [...]}`（扫描摘要），
    // 而 v16 契约里 `secrets` 是**命中条目数组**。不转换的话，带 `--secrets`
    // 的 CLI 报告过不了 v16 校验，HTML / Markdown 也拿不到命中。
    if (secretsOf(cli['secrets']) case final secrets?) 'secrets': secrets,
    // CLI 没有产出的分节：显式列出，消费方不必猜「空 = 没有」还是「空 = 没做」。
    // Set 不是 JSON 可编码类型，导出前转成排好序的列表，输出稳定。
    'unavailableSections': cliUnavailableSections.toList()..sort(),
    'producedBy': 'appinfotool-cli',
  };
}

/// 把 CLI 的 `secrets`（扫描摘要对象，或已是条目数组）规整成 v16 契约的
/// 命中条目数组；缺失（没扫）时返回 null，不写空数组。
List<Map<String, dynamic>>? secretsOf(Object? raw) {
  final List<dynamic> matches;
  if (raw is Map) {
    matches = (raw['matches'] as List?) ?? const [];
  } else if (raw is List) {
    matches = raw;
  } else {
    return null;
  }
  return [
    for (final item in matches)
      if (item is Map)
        {
          // GUI 报告的敏感信息条目用 `fingerprint`；CLI 原始字段叫 `id`。
          if (item['fingerprint'] ?? item['id'] case final fingerprint?)
            'fingerprint': fingerprint,
          if (item['ruleId'] != null) 'ruleId': item['ruleId'],
          'kind': item['kind'],
          'confidence': item['confidence'],
          'redactedValue': item['redactedValue'],
          if (item['valueSha256'] != null) 'valueSha256': item['valueSha256'],
          'location': item['location'],
          if (item['context'] != null) 'context': item['context'],
        },
  ];
}

/// 把 CLI 的 `libraries` 映射成 GUI 报告形状。
///
/// CLI 原始形状：`{dataVersion, identifiedSdks, native, components, dex, ...}`，
/// 组条目是 `{label, iconId, ruleId, count, hits}`；GUI 契约要求
/// `identifiedSdkCount`（不是 `identifiedSdks`），组条目只认 `label` / `ruleId` /
/// `iconId` / `hits`（`hits` 必填，`count` 是 CLI 额外字段）。此前直接透传，
/// 带规则的 CLI 报告在 v16 校验里会缺 `identifiedSdkCount` 与 `hits`。
Map<String, dynamic>? _alignedLibraries(Object? raw) {
  if (raw is! Map) return null;
  final libraries = raw.cast<String, dynamic>();
  Map<String, dynamic> group(Object? value) {
    final g = value is Map
        ? value.cast<String, dynamic>()
        : const <String, dynamic>{};
    return {
      'label': g['label'],
      'iconId': g['iconId'],
      'ruleId': g['ruleId'],
      'hits': g['hits'] is List ? g['hits'] : const [],
    };
  }

  final out = <String, dynamic>{
    'dataVersion': libraries['dataVersion'] is int
        ? libraries['dataVersion']
        : 0,
    'identifiedSdkCount':
        (libraries['identifiedSdks'] ?? libraries['identifiedSdkCount']) is int
        ? (libraries['identifiedSdks'] ?? libraries['identifiedSdkCount'])
        : 0,
  };
  if (libraries['kotlin'] is bool) out['kotlin'] = libraries['kotlin'];
  if (libraries['compose'] is bool) out['compose'] = libraries['compose'];
  for (final section in const ['native', 'components', 'dex']) {
    final value = libraries[section];
    if (value is List) {
      out[section] = [for (final item in value) group(item)];
    }
  }
  return out;
}
