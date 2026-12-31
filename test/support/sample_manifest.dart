// 固定样本清单：把「这批样本应该证明什么」从测试代码里拆出来。
//
// 样本本身通常不能进仓库（版权/体积/隐私），所以清单通过环境变量提供：
//   APPINFOTOOL_SAMPLE_MANIFEST=/path/to/manifest.json
//   APPINFOTOOL_SAMPLES=/path/to/samples       # 可选，默认取清单同目录
//
// 清单格式见 test/samples/manifest.example.json。本文件只做解析与校验，
// 不依赖测试框架，因此可以被任意 release gate 复用。

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

enum ManifestSampleKind { android, ios }

/// 期望的发现项基线（`ruleId` + 等级 + 置信度）。
///
/// 与 [ManifestSample.expectedFindingRules] 的分工：后者是「必须出现」的
/// **子集**断言；`expectedFindings` 是**全量快照** —— 引擎产出的发现项集合
/// 必须与清单完全一致（不多不少，等级与置信度也不能变）。任何规则改动只要
/// 让真实样本的结论变了，就必须显式更新这份清单。
class ExpectedFinding {
  final String ruleId;
  final String severity;
  final String confidence;

  const ExpectedFinding({
    required this.ruleId,
    required this.severity,
    required this.confidence,
  });

  /// 比较用的规范化键：`ruleId|severity|confidence`。
  String get key => '$ruleId|$severity|$confidence';

  static const _severities = {
    'p0',
    'p1',
    'p2',
    'p3',
    'info',
    'unknown',
  };
  static const _confidences = {
    'confirmed',
    'suspected',
    'independentCapability',
    'unknown',
  };

  factory ExpectedFinding.fromJson(Map<String, dynamic> json) {
    final ruleId = json['ruleId'];
    final severity = json['severity'];
    final confidence = json['confidence'];
    if (ruleId is! String || ruleId.isEmpty) {
      throw const FormatException('expectedFindings[].ruleId 必须是非空字符串');
    }
    if (severity is! String || !_severities.contains(severity)) {
      throw FormatException('expectedFindings[].severity 非法：$severity');
    }
    if (confidence is! String || !_confidences.contains(confidence)) {
      throw FormatException('expectedFindings[].confidence 非法：$confidence');
    }
    return ExpectedFinding(
      ruleId: ruleId,
      severity: severity,
      confidence: confidence,
    );
  }
}

/// 期望的覆盖维度基线（`id` + 状态 + 覆盖量 + 上限）。
///
/// 与 [ManifestSample.expectedCoverageIds] 的分工：后者只断言「这个维度在」；
/// `expectedCoverage` 是**全量快照** —— 每个维度的状态与数量都必须与清单一致。
/// 覆盖率口径变化（例如某维度从 `covered` 掉成 `partial`、扫描预算变了）必须
/// 显式更新清单，而不是悄悄漂移。
class ExpectedCoverage {
  final String id;
  final String status;
  final int? covered;
  final int? limit;

  const ExpectedCoverage({
    required this.id,
    required this.status,
    this.covered,
    this.limit,
  });

  /// 比较用的规范化键：`id|status|covered|limit`（空数量记作 `-`）。
  String get key => '$id|$status|${covered ?? '-'}|${limit ?? '-'}';

  /// 差异描述里用的短形式：`status|covered|limit`。
  String get summary => '$status|${covered ?? '-'}|${limit ?? '-'}';

  static const _statuses = {
    'covered',
    'partial',
    'notCovered',
    'notApplicable',
    'notScanned',
    'failed',
  };

  factory ExpectedCoverage.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final status = json['status'];
    final covered = json['covered'];
    final limit = json['limit'];
    if (id is! String || id.isEmpty) {
      throw const FormatException('expectedCoverage[].id 必须是非空字符串');
    }
    if (status is! String || !_statuses.contains(status)) {
      throw FormatException('expectedCoverage[].status 非法：$status');
    }
    if (covered != null && covered is! int) {
      throw FormatException('expectedCoverage[].covered 必须是整数或 null：$covered');
    }
    if (limit != null && limit is! int) {
      throw FormatException('expectedCoverage[].limit 必须是整数或 null：$limit');
    }
    return ExpectedCoverage(
      id: id,
      status: status,
      covered: covered as int?,
      limit: limit as int?,
    );
  }
}

/// 覆盖维度基线与实际输出的差异。空表示完全一致。
class CoverageBaselineDiff {
  /// 基线有、实际没有的维度 id。
  final List<String> missing;

  /// 实际有、基线没有的维度 id。
  final List<String> unexpected;

  /// 同一 id 的状态或数量变化：`id: 期望 status|covered|limit，实际 …`。
  final List<String> changed;

  const CoverageBaselineDiff({
    required this.missing,
    required this.unexpected,
    required this.changed,
  });

  bool get isEmpty => missing.isEmpty && unexpected.isEmpty && changed.isEmpty;

  String describe() {
    final lines = <String>[];
    if (missing.isNotEmpty) {
      lines.add('基线里有、实际未产出（${missing.length}）：${missing.join('; ')}');
    }
    if (unexpected.isNotEmpty) {
      lines.add('实际产出、基线里没有（${unexpected.length}）：${unexpected.join('; ')}');
    }
    if (changed.isNotEmpty) {
      lines.add('状态或数量变化（${changed.length}）：\n  ${changed.join('\n  ')}');
    }
    return lines.join('\n');
  }
}

/// 比较期望覆盖基线与实际覆盖条目（按 `id` 对齐）。
///
/// 维度 id 在报告里唯一；状态、`covered`、`limit` 任一变化都算差异。
CoverageBaselineDiff compareCoverage(
  List<ExpectedCoverage> expected,
  Iterable<ExpectedCoverage> actual,
) {
  final expectedById = {for (final item in expected) item.id: item};
  final actualById = {for (final item in actual) item.id: item};

  final missing = expectedById.keys
      .where((id) => !actualById.containsKey(id))
      .toList()
    ..sort();
  final unexpected = actualById.keys
      .where((id) => !expectedById.containsKey(id))
      .toList()
    ..sort();
  final changed = <String>[];
  for (final entry in expectedById.entries) {
    final actualEntry = actualById[entry.key];
    if (actualEntry == null) continue;
    if (entry.value.key != actualEntry.key) {
      changed.add(
        '${entry.key}: 期望 ${entry.value.summary}，实际 ${actualEntry.summary}',
      );
    }
  }
  changed.sort();
  return CoverageBaselineDiff(
    missing: missing,
    unexpected: unexpected,
    changed: changed,
  );
}

/// 引擎产出与期望基线的差异。空表示完全一致。
class FindingBaselineDiff {
  /// 期望有、实际没有（按多重集计数）。
  final List<String> missing;

  /// 实际有、期望没有（按多重集计数）。
  final List<String> unexpected;

  const FindingBaselineDiff({required this.missing, required this.unexpected});

  bool get isEmpty => missing.isEmpty && unexpected.isEmpty;

  String describe() {
    final lines = <String>[];
    if (missing.isNotEmpty) {
      lines.add('基线里有、实际未产出（${missing.length}）：${missing.join('; ')}');
    }
    if (unexpected.isNotEmpty) {
      lines.add('实际产出、基线里没有（${unexpected.length}）：${unexpected.join('; ')}');
    }
    return lines.join('\n');
  }
}

/// 比较期望基线与实际发现项（`ruleId|severity|confidence` 多重集）。
///
/// 按多重集比较：同一条规则若出现两次，基线也要写两次；顺序不敏感。
FindingBaselineDiff compareFindings(
  List<ExpectedFinding> expected,
  Iterable<String> actual,
) {
  final expectedCounts = <String, int>{};
  for (final item in expected) {
    expectedCounts[item.key] = (expectedCounts[item.key] ?? 0) + 1;
  }
  final actualCounts = <String, int>{};
  for (final key in actual) {
    actualCounts[key] = (actualCounts[key] ?? 0) + 1;
  }

  final missing = <String>[];
  for (final entry in expectedCounts.entries) {
    final extra = entry.value - (actualCounts[entry.key] ?? 0);
    for (var i = 0; i < extra; i++) {
      missing.add(entry.key);
    }
  }
  final unexpected = <String>[];
  for (final entry in actualCounts.entries) {
    final extra = entry.value - (expectedCounts[entry.key] ?? 0);
    for (var i = 0; i < extra; i++) {
      unexpected.add(entry.key);
    }
  }
  missing.sort();
  unexpected.sort();
  return FindingBaselineDiff(missing: missing, unexpected: unexpected);
}

class ManifestSample {
  final String file;
  final ManifestSampleKind kind;
  final String sha256;
  final List<String> expectedFindingRules;
  final List<String> expectedEvidenceSources;
  final List<String> expectedCoverageIds;

  /// 全量发现项基线（`ruleId` + 等级 + 置信度）；为空表示未提供，只做子集断言。
  final List<ExpectedFinding> expectedFindings;

  /// 全量覆盖维度基线（`id` + 状态 + 覆盖量 + 上限）；为空表示未提供。
  final List<ExpectedCoverage> expectedCoverage;

  const ManifestSample({
    required this.file,
    required this.kind,
    required this.sha256,
    this.expectedFindingRules = const [],
    this.expectedEvidenceSources = const [],
    this.expectedCoverageIds = const [],
    this.expectedFindings = const [],
    this.expectedCoverage = const [],
  });

  factory ManifestSample.fromJson(Map<String, dynamic> json) {
    final file = json['file'];
    final kind = json['kind'];
    final sha = json['sha256'];
    if (file is! String || file.isEmpty) {
      throw const FormatException('sample.file 必须是非空字符串');
    }
    if (kind != 'android' && kind != 'ios') {
      throw FormatException('sample.kind 必须是 android 或 ios：$kind');
    }
    if (sha is! String || !RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(sha)) {
      throw const FormatException('sample.sha256 必须是 64 位十六进制');
    }
    List<String> strings(Object? raw) => raw is List
        ? raw.whereType<String>().toList(growable: false)
        : const [];
    final expectedFindings = <ExpectedFinding>[];
    final rawFindings = json['expectedFindings'];
    if (rawFindings != null) {
      if (rawFindings is! List) {
        throw const FormatException('sample.expectedFindings 必须是数组');
      }
      for (final item in rawFindings) {
        if (item is! Map<String, dynamic>) {
          throw const FormatException('sample.expectedFindings[] 必须是对象');
        }
        expectedFindings.add(ExpectedFinding.fromJson(item));
      }
    }
    final expectedCoverage = <ExpectedCoverage>[];
    final rawCoverage = json['expectedCoverage'];
    if (rawCoverage != null) {
      if (rawCoverage is! List) {
        throw const FormatException('sample.expectedCoverage 必须是数组');
      }
      for (final item in rawCoverage) {
        if (item is! Map<String, dynamic>) {
          throw const FormatException('sample.expectedCoverage[] 必须是对象');
        }
        expectedCoverage.add(ExpectedCoverage.fromJson(item));
      }
    }
    return ManifestSample(
      file: file,
      kind: kind == 'android'
          ? ManifestSampleKind.android
          : ManifestSampleKind.ios,
      sha256: sha.toLowerCase(),
      expectedFindingRules: strings(json['expectedFindingRules']),
      expectedEvidenceSources: strings(json['expectedEvidenceSources']),
      expectedCoverageIds: strings(json['expectedCoverageIds']),
      expectedFindings: expectedFindings,
      expectedCoverage: expectedCoverage,
    );
  }
}

class SampleManifest {
  final String path;
  final List<ManifestSample> samples;

  const SampleManifest({required this.path, required this.samples});

  static SampleManifest? fromEnvironment() {
    final path = Platform.environment['APPINFOTOOL_SAMPLE_MANIFEST'];
    if (path == null || path.isEmpty) return null;
    return fromFile(path);
  }

  /// 从清单文件加载（仓库内 `test/samples/manifest.json` 或外部清单）。
  static SampleManifest fromFile(String path) {
    final file = File(path);
    if (!file.existsSync()) {
      throw FormatException('APPINFOTOOL_SAMPLE_MANIFEST 不存在：$path');
    }
    final decoded = jsonDecode(file.readAsStringSync());
    if (decoded is! Map<String, dynamic> || decoded['samples'] is! List) {
      throw const FormatException('样本清单必须是 {"samples": [...]}');
    }
    final samples = (decoded['samples'] as List)
        .whereType<Map<String, dynamic>>()
        .map(ManifestSample.fromJson)
        .toList(growable: false);
    if (samples.isEmpty) {
      throw const FormatException('样本清单为空');
    }
    return SampleManifest(path: path, samples: samples);
  }

  /// 清单所在目录；`APPINFOTOOL_SAMPLES` 显式设置时以它为准。
  String get sampleDirectory {
    final override = Platform.environment['APPINFOTOOL_SAMPLES'];
    if (override != null && override.isNotEmpty) return override;
    return File(path).parent.path;
  }

  File fileOf(ManifestSample sample) =>
      File('$sampleDirectory${Platform.pathSeparator}${sample.file}');

  /// 返回 null 表示 SHA 匹配；否则返回可读原因。
  Future<String?> verifySha(ManifestSample sample) async {
    final file = fileOf(sample);
    if (!file.existsSync()) return '文件不存在：${file.path}';
    final digest = sha256.convert(await file.readAsBytes()).toString();
    if (digest != sample.sha256) {
      return 'SHA-256 不匹配：期望 ${sample.sha256}，实际 $digest';
    }
    return null;
  }
}
