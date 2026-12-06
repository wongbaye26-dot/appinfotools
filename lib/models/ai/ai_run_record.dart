import 'dart:convert';

/// 一次 AI 研判的存档。
///
/// 只存「当时的结论」与「当时的报告文本」，不存完整证据包：
/// 证据包里包含样本字符串（即使脱敏过），无上限落盘等于把审计材料
/// 永久留在磁盘上。报告文本已包含证据索引（id/类型/摘要），复查够用。
class AiRunRecord {
  const AiRunRecord({
    required this.id,
    required this.createdAt,
    required this.mode,
    required this.title,
    required this.provider,
    required this.model,
    required this.language,
    required this.status,
    required this.severityCounts,
    required this.batchesSucceeded,
    required this.batchesFailed,
    required this.evidenceCount,
    required this.markdown,
    required this.resultJson,
    this.packagePath,
  });

  final String id;
  final DateTime createdAt;

  /// `single` 或 `diff`。
  final String mode;

  /// 展示名：单包为应用名/文件名，对比为 `A → B`。
  final String title;
  final String provider;
  final String model;
  final String language;

  /// 总体状态（confirmed / suspected / capability_only / insufficient / unknown）。
  final String status;

  /// 严重度 → 族数，例如 `{"high": 2, "medium": 1}`。
  final Map<String, int> severityCounts;
  final int batchesSucceeded;
  final int batchesFailed;
  final int evidenceCount;

  /// 生成时的 Markdown 报告（含证据索引）。
  final String markdown;

  /// `ai-report-1` 契约的 JSON，便于以后按结构化数据重渲染。
  final Map<String, Object?> resultJson;

  /// 被分析的包路径（可能已被移动/删除，仅作参考）。
  final String? packagePath;

  Map<String, Object?> toJson() => {
        'id': id,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'mode': mode,
        'title': title,
        'provider': provider,
        'model': model,
        'language': language,
        'status': status,
        'severityCounts': severityCounts,
        'batchesSucceeded': batchesSucceeded,
        'batchesFailed': batchesFailed,
        'evidenceCount': evidenceCount,
        'markdown': markdown,
        'resultJson': resultJson,
        if (packagePath != null) 'packagePath': packagePath,
      };

  static AiRunRecord? fromJson(Object? value) {
    if (value is! Map) return null;
    String? str(Object? v) => v is String && v.isNotEmpty ? v : null;
    int intOr0(Object? v) => v is int ? v : 0;
    final id = str(value['id']);
    final createdAt = DateTime.tryParse(str(value['createdAt']) ?? '');
    if (id == null || createdAt == null) return null;
    final counts = <String, int>{};
    final rawCounts = value['severityCounts'];
    if (rawCounts is Map) {
      for (final entry in rawCounts.entries) {
        if (entry.key is String && entry.value is int) {
          counts[entry.key as String] = entry.value as int;
        }
      }
    }
    final markdown = value['markdown'];
    final result = value['resultJson'];
    if (markdown is! String || result is! Map) return null;
    return AiRunRecord(
      id: id,
      createdAt: createdAt,
      mode: str(value['mode']) ?? 'single',
      title: str(value['title']) ?? id,
      provider: str(value['provider']) ?? '-',
      model: str(value['model']) ?? '-',
      language: str(value['language']) ?? 'zh',
      status: str(value['status']) ?? 'unknown',
      severityCounts: counts,
      batchesSucceeded: intOr0(value['batchesSucceeded']),
      batchesFailed: intOr0(value['batchesFailed']),
      evidenceCount: intOr0(value['evidenceCount']),
      markdown: markdown,
      resultJson: result.cast<String, Object?>(),
      packagePath: str(value['packagePath']),
    );
  }

  /// 从已生成的报告文本与结果 JSON 构造；`id` 由调用方给出。
  static AiRunRecord fromReport({
    required String id,
    required DateTime createdAt,
    required String mode,
    required String title,
    required String markdown,
    required Map<String, Object?> resultJson,
    String? packagePath,
  }) {
    final metadata = resultJson['metadata'];
    final overall = resultJson['overall'];
    final families = resultJson['families'];
    final counts = <String, int>{};
    if (families is List) {
      for (final family in families) {
        if (family is Map) {
          final sev = family['severity'];
          if (sev is String) counts[sev] = (counts[sev] ?? 0) + 1;
        }
      }
    }
    return AiRunRecord(
      id: id,
      createdAt: createdAt,
      mode: mode,
      title: title,
      provider:
          metadata is Map ? (metadata['provider'] as String? ?? '-') : '-',
      model: metadata is Map ? (metadata['model'] as String? ?? '-') : '-',
      language:
          metadata is Map ? (metadata['language'] as String? ?? 'zh') : 'zh',
      status: overall is Map
          ? (overall['status'] as String? ?? 'unknown')
          : 'unknown',
      severityCounts: counts,
      batchesSucceeded: resultJson['batchesSucceeded'] is int
          ? resultJson['batchesSucceeded'] as int
          : 0,
      batchesFailed: resultJson['batchesFailed'] is int
          ? resultJson['batchesFailed'] as int
          : 0,
      evidenceCount: resultJson['evidence'] is List
          ? (resultJson['evidence'] as List).length
          : 0,
      markdown: markdown,
      resultJson: resultJson,
      packagePath: packagePath,
    );
  }

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());
}
