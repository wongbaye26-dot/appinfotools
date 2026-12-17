// 历史 run 的深度差异（V3 F05）。
//
// 输入是 `AnalysisRun.snapshot`（报告 JSON），不重新解析安装包：历史对比的
// 含义是「当时看到的事实之间差什么」，重新解析会把「工具变了」混进「应用变了」。
//
// 状态语义：
// - added / removed：一侧有、另一侧没有；
// - modified：两侧都有但事实变了（严重程度、覆盖状态）；
// - unknown：这一侧没有该段（旧 schema 或未采集），不能当成「没有」；
// - notComparable：包名不同 / 某一侧没有快照，整体不比较。

import 'package:apk_info_tool/models/analysis/analysis_run.dart';
import 'package:analysis_model/analysis_model.dart';

enum RunChangeKind { added, removed, modified, unknown, unchanged }

class RunComparisonEntry {
  final String id;
  final String label;
  final String? left;
  final String? right;
  final RunChangeKind change;

  const RunComparisonEntry({
    required this.id,
    required this.label,
    required this.change,
    this.left,
    this.right,
  });
}

class RunComparison {
  /// 能否比较。为 false 时 [notComparableReason] 说明原因（i18n key 后缀）。
  final bool comparable;
  final String? notComparableReason;
  final int leftSchemaVersion;
  final int rightSchemaVersion;
  final List<RunComparisonEntry> facts;
  final List<RunComparisonEntry> findings;
  final List<RunComparisonEntry> permissions;
  final List<RunComparisonEntry> sdks;
  final List<RunComparisonEntry> coverage;

  /// 逐文件的制品清单差异（security.artifacts）。
  final List<RunComparisonEntry> artifacts;

  /// SBOM 组件差异（`sbom.components`）：id 相同但版本或许可证声明不同记 modified。
  final List<RunComparisonEntry> components;

  const RunComparison({
    required this.comparable,
    required this.leftSchemaVersion,
    required this.rightSchemaVersion,
    this.notComparableReason,
    this.facts = const [],
    this.findings = const [],
    this.permissions = const [],
    this.sdks = const [],
    this.coverage = const [],
    this.artifacts = const [],
    this.components = const [],
  });

  /// 只统计有变化的条目。
  Map<RunChangeKind, int> get counts {
    final result = <RunChangeKind, int>{};
    for (final entry in [
      ...facts,
      ...findings,
      ...permissions,
      ...sdks,
      ...coverage,
      ...artifacts,
      ...components,
    ]) {
      if (entry.change == RunChangeKind.unchanged) continue;
      result[entry.change] = (result[entry.change] ?? 0) + 1;
    }
    return result;
  }

  static RunComparison compare(AnalysisRun left, AnalysisRun right) {
    final leftFacts = _RunFacts.fromRun(left);
    final rightFacts = _RunFacts.fromRun(right);
    final leftSchema = leftFacts.schemaVersion;
    final rightSchema = rightFacts.schemaVersion;

    String? reason;
    if (!leftFacts.hasSnapshot || !rightFacts.hasSnapshot) {
      reason = 'snapshot_missing';
    } else if (leftFacts.packageName != null &&
        rightFacts.packageName != null &&
        leftFacts.packageName != rightFacts.packageName) {
      reason = 'package_mismatch';
    }

    final facts = <RunComparisonEntry>[
      _scalar('versionName', 'versionName', leftFacts.versionName,
          rightFacts.versionName),
      _scalar('packageName', 'packageName', leftFacts.packageName,
          rightFacts.packageName),
      _scalar('sha256', 'sha256', leftFacts.sha256, rightFacts.sha256),
      _scalar(
          'evidenceCount',
          'evidenceCount',
          leftFacts.evidenceCount?.toString(),
          rightFacts.evidenceCount?.toString()),
      _scalar(
          'permissionCount',
          'permissionCount',
          leftFacts.permissions.length.toString(),
          rightFacts.permissions.length.toString()),
      _scalar('sdkCount', 'sdkCount', leftFacts.sdkLabels.length.toString(),
          rightFacts.sdkLabels.length.toString()),
    ];

    return RunComparison(
      comparable: reason == null,
      notComparableReason: reason,
      leftSchemaVersion: leftSchema,
      rightSchemaVersion: rightSchema,
      facts: facts,
      findings: _mapDiff(
        leftFacts.findings,
        rightFacts.findings,
        (key, value) => RunComparisonEntry(
          id: key,
          label: value ?? '',
          change: RunChangeKind.unchanged,
        ),
      ),
      permissions: _setDiff(leftFacts.permissions, rightFacts.permissions),
      sdks: _setDiff(leftFacts.sdkLabels, rightFacts.sdkLabels),
      coverage: _mapDiff(
        leftFacts.coverage,
        rightFacts.coverage,
        (key, value) => RunComparisonEntry(
          id: key,
          label: key,
          change: RunChangeKind.unchanged,
        ),
      ),
      artifacts: _mapDiff(
        leftFacts.artifacts,
        rightFacts.artifacts,
        (key, value) => RunComparisonEntry(
          id: key,
          label: key,
          change: RunChangeKind.unchanged,
        ),
      ),
      components: _mapDiff(
        leftFacts.components,
        rightFacts.components,
        (key, value) => RunComparisonEntry(
          id: key,
          label: value ?? '',
          change: RunChangeKind.unchanged,
        ),
      ),
    );
  }

  static RunComparisonEntry _scalar(
    String id,
    String label,
    String? left,
    String? right,
  ) {
    final change = left == null || right == null
        ? (left == right ? RunChangeKind.unchanged : RunChangeKind.unknown)
        : (left == right ? RunChangeKind.unchanged : RunChangeKind.modified);
    return RunComparisonEntry(
      id: id,
      label: label,
      left: left,
      right: right,
      change: change,
    );
  }

  static List<RunComparisonEntry> _setDiff(
      Set<String> left, Set<String> right) {
    final entries = <RunComparisonEntry>[
      for (final item in left.difference(right))
        RunComparisonEntry(
          id: item,
          label: item,
          left: item,
          change: RunChangeKind.removed,
        ),
      for (final item in right.difference(left))
        RunComparisonEntry(
          id: item,
          label: item,
          right: item,
          change: RunChangeKind.added,
        ),
    ];
    entries.sort((a, b) => a.id.compareTo(b.id));
    return entries;
  }

  static List<RunComparisonEntry> _mapDiff(
    Map<String, String> left,
    Map<String, String> right,
    RunComparisonEntry Function(String key, String? value) build,
  ) {
    final entries = <RunComparisonEntry>[];
    for (final key in {...left.keys, ...right.keys}) {
      final a = left[key];
      final b = right[key];
      if (a == null && b == null) continue;
      final change = a == null
          ? RunChangeKind.added
          : b == null
              ? RunChangeKind.removed
              : a == b
                  ? RunChangeKind.unchanged
                  : RunChangeKind.modified;
      if (change == RunChangeKind.unchanged) continue;
      entries.add(RunComparisonEntry(
        id: key,
        label: build(key, b ?? a).label,
        left: a,
        right: b,
        change: change,
      ));
    }
    entries.sort((a, b) => a.id.compareTo(b.id));
    return entries;
  }
}

class _RunFacts {
  final int schemaVersion;
  final bool hasSnapshot;
  final String? packageName;
  final String? versionName;
  final String? sha256;
  final Set<String> permissions;
  final Set<String> sdkLabels;
  final Map<String, String> findings;
  final Map<String, String> coverage;
  final Map<String, String> artifacts;
  final Map<String, String> components;
  final int? evidenceCount;

  const _RunFacts({
    required this.schemaVersion,
    required this.hasSnapshot,
    required this.permissions,
    required this.sdkLabels,
    required this.findings,
    required this.coverage,
    this.artifacts = const {},
    this.components = const {},
    this.packageName,
    this.versionName,
    this.sha256,
    this.evidenceCount,
  });

  static _RunFacts fromRun(AnalysisRun run) {
    final snapshot = run.snapshot;
    if (snapshot == null) {
      return _RunFacts(
        schemaVersion: 0,
        hasSnapshot: false,
        permissions: const {},
        sdkLabels: const {},
        findings: const {},
        coverage: const {},
        artifacts: const {},
      );
    }
    final application = _map(snapshot['application']);
    final security = _map(snapshot['security']);
    final input = _map(snapshot['inputArtifact']);
    final libraries = _map(snapshot['libraries']);
    final sbom = _map(snapshot['sbom']);
    final components = <String, String>{};
    for (final item in _list(sbom['components'])) {
      final component = _map(item);
      final id = component['id'];
      if (id is! String || id.isEmpty) continue;
      final name =
          component['name'] is String ? component['name'] as String : id;
      final version = component['version'];
      final base =
          version is String && version.isNotEmpty ? '$name@$version' : name;
      final rawLicenses = component['licenses'];
      final licenses = rawLicenses is List
          ? rawLicenses
              .whereType<String>()
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toList(growable: false)
          : const <String>[];
      // 值里拼上许可证声明，许可证变化才会被 _mapDiff 判成 modified；
      // 没有声明时保持旧格式，既有标签不变。
      components[id] =
          licenses.isEmpty ? base : '$base [${licenses.join(', ')}]';
    }

    final permissions = <String>{
      for (final item in _list(application['permissions']))
        if (item is String) item,
    };

    final sdkLabels = <String>{};
    for (final key in ['native', 'components', 'dex']) {
      for (final group in _list(libraries[key])) {
        final map = _map(group);
        final label = map['label'];
        if (label is String && label.isNotEmpty) sdkLabels.add(label);
      }
    }

    final findings = <String, String>{};
    for (final raw in _list(snapshot['findings'])) {
      final finding = _map(raw);
      final ruleId = finding['ruleId'];
      if (ruleId is! String) continue;
      final evidence = _list(finding['evidence']);
      final first = evidence.isEmpty ? null : _map(evidence.first);
      final fingerprint = FindingFingerprint.of(
        ruleId: ruleId,
        platform: finding['platform'] as String? ?? 'unknown',
        location: (first?['locationCode'] ?? first?['location']) as String?,
        value: first?['detailCode'] as String?,
      );
      findings[fingerprint] = finding['severity'] as String? ?? '';
    }

    final artifacts = <String, String>{};
    final inventory = _map(security['artifacts']);
    for (final raw in _list(inventory['entries'])) {
      final entry = _map(raw);
      final path = entry['path'];
      if (path is String && path.isNotEmpty) {
        artifacts[path] = entry['kind'] as String? ?? 'unknown';
      }
    }

    final coverage = <String, String>{};
    final coverageMap = _map(snapshot['coverage']);
    for (final raw in _list(coverageMap['entries'])) {
      final entry = _map(raw);
      final id = entry['id'];
      if (id is String) coverage[id] = entry['status'] as String? ?? 'unknown';
    }

    return _RunFacts(
      schemaVersion: snapshot['reportSchemaVersion'] as int? ?? 0,
      hasSnapshot: true,
      packageName: application['packageName'] as String?,
      versionName: application['versionName'] as String?,
      sha256: input['sha256'] as String?,
      permissions: permissions,
      sdkLabels: sdkLabels,
      findings: findings,
      coverage: coverage,
      artifacts: artifacts,
      components: components,
      evidenceCount: _list(security['evidence']).length,
    );
  }

  static Map<String, dynamic> _map(Object? value) =>
      value is Map ? value.cast<String, dynamic>() : const {};

  static List<Object?> _list(Object? value) => value is List ? value : const [];
}
