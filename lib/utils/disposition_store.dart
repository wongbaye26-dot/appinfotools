// 误报处置的持久化（V3 F06）。
//
// 存到应用支持目录的 `dispositions.json`：跨分析会话有效，且与报告/库识别
// 等其它数据分开（清缓存不会误删用户的判断）。
//
// 只存指纹与结论，不存发现原文：规则改文案后处置仍然指向「那类问题」。

import 'dart:convert';
import 'dart:io';

import 'package:apk_info_tool/utils/tool_paths.dart';
import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';

final _log = Logger('DispositionStore');

enum FindingDisposition {
  accepted('accepted'),
  falsePositive('false_positive'),
  wontFix('wont_fix');

  const FindingDisposition(this.jsonValue);

  final String jsonValue;

  static FindingDisposition? fromJson(Object? value) {
    for (final item in values) {
      if (item.jsonValue == value) return item;
    }
    return null;
  }
}

@immutable
class FindingDispositionRecord {
  final String fingerprint;
  final FindingDisposition disposition;
  final String? note;
  final DateTime updatedAt;

  const FindingDispositionRecord({
    required this.fingerprint,
    required this.disposition,
    this.note,
    required this.updatedAt,
  });

  Map<String, Object?> toJson() => {
        'disposition': disposition.jsonValue,
        if (note != null && note!.isNotEmpty) 'note': note,
        'updatedAt': updatedAt.toUtc().toIso8601String(),
      };

  static FindingDispositionRecord? fromJson(
    String fingerprint,
    Map<String, Object?> json,
  ) {
    final disposition = FindingDisposition.fromJson(json['disposition']);
    if (disposition == null) return null;
    return FindingDispositionRecord(
      fingerprint: fingerprint,
      disposition: disposition,
      note: json['note'] as String?,
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }
}

class DispositionStore {
  DispositionStore._({Directory? directory}) : _directory = directory;

  static DispositionStore instance = DispositionStore._();

  /// 测试用：换到临时目录并清空缓存。
  @visibleForTesting
  static void debugUseDirectory(Directory? directory) {
    instance = DispositionStore._(directory: directory);
  }

  final Directory? _directory;
  final Map<String, FindingDispositionRecord> _records = {};
  bool _loaded = false;

  /// 全部处置（按指纹索引）。
  Map<String, FindingDispositionRecord> get records =>
      Map.unmodifiable(_records);

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    final file = await _file();
    if (file == null || !file.existsSync()) return;
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map) return;
      for (final entry in decoded.entries) {
        final value = entry.value;
        if (value is! Map) continue;
        final record = FindingDispositionRecord.fromJson(
          '${entry.key}',
          value.cast<String, Object?>(),
        );
        if (record != null) _records[record.fingerprint] = record;
      }
    } catch (error) {
      _log.warning('读取处置记录失败，按空处理: $error');
    }
  }

  Future<void> set(
    String fingerprint,
    FindingDisposition disposition, {
    String? note,
  }) async {
    await ensureLoaded();
    _records[fingerprint] = FindingDispositionRecord(
      fingerprint: fingerprint,
      disposition: disposition,
      note: note,
      updatedAt: DateTime.now().toUtc(),
    );
    await _save();
  }

  Future<void> clear(String fingerprint) async {
    await ensureLoaded();
    if (_records.remove(fingerprint) != null) await _save();
  }

  Map<FindingDisposition, int> get counts {
    final result = <FindingDisposition, int>{};
    for (final record in _records.values) {
      result[record.disposition] = (result[record.disposition] ?? 0) + 1;
    }
    return result;
  }

  Future<File?> _file() async {
    final directory = _directory ?? Directory(ToolPaths.appSupportDir);
    return File('${directory.path}/dispositions.json');
  }

  Future<void> _save() async {
    final file = await _file();
    if (file == null) return;
    try {
      await file.parent.create(recursive: true);
      final payload = {
        for (final entry in _records.entries) entry.key: entry.value.toJson(),
      };
      await file.writeAsString(
        const JsonEncoder.withIndent('  ').convert(payload),
      );
    } catch (error) {
      _log.warning('写入处置记录失败: $error');
    }
  }
}
