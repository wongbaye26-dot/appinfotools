import 'dart:convert';
import 'dart:io';

import 'package:apk_info_tool/models/ai/ai_run_record.dart';

/// AI 研判历史的本地仓库。
///
/// 目录结构：
/// ```
/// <root>/ai_runs/<id>.json
/// <root>/ai_runs/index.json
/// ```
///
/// 与 `AnalysisRunRepository` 同一套约定：单条独立文件、索引可重建、
/// 先写临时文件再 rename。区别是 AI 结果**只增不覆盖**（同一 id 重写
/// 只用于失败重试），且最多保留 50 条 —— 报告含证据摘要，无上限保留
/// 会把磁盘当成归档库。
class AiRunSummary {
  const AiRunSummary({
    required this.id,
    required this.createdAt,
    required this.mode,
    required this.title,
    required this.status,
    required this.provider,
    required this.model,
    required this.severityCounts,
    required this.evidenceCount,
  });

  final String id;
  final DateTime createdAt;
  final String mode;
  final String title;
  final String status;
  final String provider;
  final String model;
  final Map<String, int> severityCounts;
  final int evidenceCount;
}

class AiRunStore {
  AiRunStore(this.root, {this.maxRuns = 50});

  static const String directoryName = 'ai_runs';
  static const String indexFileName = 'index.json';
  static const int indexSchemaVersion = 1;
  static final RegExp _idPattern = RegExp(r'^[A-Za-z0-9_-]{1,80}$');

  final Directory root;
  final int maxRuns;

  Directory get _dir =>
      Directory('${root.path}${Platform.pathSeparator}$directoryName');

  File get _index =>
      File('${_dir.path}${Platform.pathSeparator}$indexFileName');

  File _file(String id) =>
      File('${_dir.path}${Platform.pathSeparator}$id.json');

  static bool isValidId(String id) => _idPattern.hasMatch(id);

  Future<void> _ensureDir() async {
    if (!_dir.existsSync()) await _dir.create(recursive: true);
  }

  /// 保存一条记录并更新索引。写入顺序是先文件后索引：
  /// 索引写失败最多让这条记录暂时不可见，不会出现「索引有、文件没有」。
  Future<AiRunRecord> save(AiRunRecord record) async {
    if (!isValidId(record.id)) {
      throw ArgumentError.value(record.id, 'id', '不安全的 id');
    }
    await _ensureDir();
    final tmp = File('${_file(record.id).path}.tmp');
    await tmp.writeAsString(record.encode(), flush: true);
    await tmp.rename(_file(record.id).path);
    final summaries = await listSummaries();
    await _writeIndex([
      _summaryOf(record),
      ...summaries.where((s) => s.id != record.id),
    ]);
    return record;
  }

  Future<List<AiRunSummary>> listSummaries() async {
    final file = _index;
    if (!file.existsSync()) return const [];
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return const [];
      final version = decoded['schemaVersion'];
      final entries = decoded['entries'];
      if (version != indexSchemaVersion || entries is! List) return const [];
      final result = <AiRunSummary>[];
      for (final entry in entries) {
        final summary = _summaryFromJson(entry);
        if (summary != null) result.add(summary);
      }
      return result;
    } catch (_) {
      // 索引损坏时返回空表；重建由 `rebuildIndex()` 负责，不在这里静默猜。
      return const [];
    }
  }

  Future<AiRunRecord?> load(String id) async {
    if (!isValidId(id)) return null;
    final file = _file(id);
    if (!file.existsSync()) return null;
    try {
      return AiRunRecord.fromJson(jsonDecode(await file.readAsString()));
    } catch (_) {
      return null;
    }
  }

  Future<void> delete(String id) async {
    if (!isValidId(id)) return;
    final file = _file(id);
    if (file.existsSync()) await file.delete();
    final summaries = await listSummaries();
    await _writeIndex(summaries.where((s) => s.id != id).toList());
  }

  Future<void> clear() async {
    if (_dir.existsSync()) {
      for (final entity in _dir.listSync()) {
        if (entity is File) entity.deleteSync();
      }
    }
  }

  /// 从磁盘上的单条文件重建索引（索引丢失/损坏时使用）。
  Future<List<AiRunSummary>> rebuildIndex() async {
    if (!_dir.existsSync()) return const [];
    final records = <AiRunRecord>[];
    for (final entity in _dir.listSync()) {
      if (entity is! File || !entity.path.endsWith('.json')) continue;
      if (entity.path.endsWith(indexFileName)) continue;
      try {
        final record = AiRunRecord.fromJson(
          jsonDecode(await entity.readAsString()),
        );
        if (record != null) records.add(record);
      } catch (_) {
        // 坏文件跳过：一条坏记录不能拖垮整个历史。
      }
    }
    records.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final summaries = records.map(_summaryOf).toList();
    await _writeIndex(summaries);
    return summaries;
  }

  Future<void> _writeIndex(List<AiRunSummary> summaries) async {
    await _ensureDir();
    final trimmed = summaries.take(maxRuns).toList();
    for (final removed in summaries.skip(maxRuns)) {
      final file = _file(removed.id);
      if (file.existsSync()) await file.delete();
    }
    final tmp = File('${_index.path}.tmp');
    await tmp.writeAsString(
      const JsonEncoder.withIndent('  ').convert({
        'schemaVersion': indexSchemaVersion,
        'entries': [for (final s in trimmed) _summaryToJson(s)],
      }),
      flush: true,
    );
    await tmp.rename(_index.path);
  }

  AiRunSummary _summaryOf(AiRunRecord record) => AiRunSummary(
        id: record.id,
        createdAt: record.createdAt,
        mode: record.mode,
        title: record.title,
        status: record.status,
        provider: record.provider,
        model: record.model,
        severityCounts: record.severityCounts,
        evidenceCount: record.evidenceCount,
      );

  Map<String, Object?> _summaryToJson(AiRunSummary s) => {
        'id': s.id,
        'createdAt': s.createdAt.toUtc().toIso8601String(),
        'mode': s.mode,
        'title': s.title,
        'status': s.status,
        'provider': s.provider,
        'model': s.model,
        'severityCounts': s.severityCounts,
        'evidenceCount': s.evidenceCount,
      };

  AiRunSummary? _summaryFromJson(Object? value) {
    if (value is! Map) return null;
    final id = value['id'];
    final createdAt = DateTime.tryParse(value['createdAt'] as String? ?? '');
    if (id is! String || createdAt == null || !isValidId(id)) return null;
    final counts = <String, int>{};
    final raw = value['severityCounts'];
    if (raw is Map) {
      for (final entry in raw.entries) {
        if (entry.key is String && entry.value is int) {
          counts[entry.key as String] = entry.value as int;
        }
      }
    }
    return AiRunSummary(
      id: id,
      createdAt: createdAt,
      mode: value['mode'] as String? ?? 'single',
      title: value['title'] as String? ?? id,
      status: value['status'] as String? ?? 'unknown',
      provider: value['provider'] as String? ?? '-',
      model: value['model'] as String? ?? '-',
      severityCounts: counts,
      evidenceCount:
          value['evidenceCount'] is int ? value['evidenceCount'] as int : 0,
    );
  }
}
