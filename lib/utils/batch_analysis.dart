import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:app_analysis/app_analysis.dart';
import 'package:path/path.dart' as p;

/// 批量分析中单个包的状态。
enum BatchItemState { queued, running, done, failed, cancelled }

/// 一个待分析项（UI 直接持有并随 runner 更新）。
class BatchItem {
  final String path;
  BatchItemState state;
  BatchSummary? summary;
  String? error;

  BatchItem({required this.path, this.state = BatchItemState.queued});

  String get fileName => p.basename(path);
}

/// 批量分析的汇总行。
///
/// 字段只来自无头分析的**实际输出**；缺失（例如 AAB / IPA 没有安全审计）保持
/// `null` 或 `securityUnavailable=true`，不折算成「0 条发现」。
class BatchSummary {
  final String path;
  final String fileName;
  final int fileSize;
  final String platform;
  final String? archiveType;
  final String? appName;
  final String? packageId;
  final String? versionName;
  final String? signerSha256;
  final String? signerSubject;

  /// `null` = 本次没有安全分析（不是 0 条）。
  final int? findingCount;

  /// 缺失的严重度不出现；取值时用 [countOf]。
  final Map<String, int> severityCounts;

  /// `true` = 本次没有产出 security（例如 AAB / IPA 无头路径）。
  final bool securityUnavailable;

  /// 最严重的几条规则 id（最多 3 条），仅用于表格里快速辨认。
  final List<String> topRules;

  final String? error;
  final int elapsedMs;

  const BatchSummary({
    required this.path,
    required this.fileName,
    required this.fileSize,
    required this.platform,
    this.archiveType,
    this.appName,
    this.packageId,
    this.versionName,
    this.signerSha256,
    this.signerSubject,
    this.findingCount,
    this.severityCounts = const {},
    this.securityUnavailable = false,
    this.topRules = const [],
    this.error,
    this.elapsedMs = 0,
  });

  int countOf(String severity) => severityCounts[severity] ?? 0;

  /// 是否有风险档位（P0–P3）的发现。
  bool get hasRisk =>
      countOf('p0') + countOf('p1') + countOf('p2') + countOf('p3') > 0;

  factory BatchSummary.fromOutcome(
    Map<String, dynamic> json, {
    required String path,
    required int elapsedMs,
  }) {
    final file = json['file'];
    final fileMap = file is Map ? file.cast<String, dynamic>() : const {};
    final pkg = json['package'];
    final pkgMap = pkg is Map ? pkg.cast<String, dynamic>() : const {};
    final signature = json['signature'];
    final sigMap =
        signature is Map ? signature.cast<String, dynamic>() : const {};

    String? signerSha256;
    String? signerSubject;
    final certs = sigMap['certificates'];
    if (certs is List && certs.isNotEmpty && certs.first is Map) {
      final cert = (certs.first as Map).cast<String, dynamic>();
      signerSha256 = cert['sha256']?.toString();
      signerSubject = cert['subject']?.toString();
    }

    final security = json['security'];
    final secMap = security is Map ? security.cast<String, dynamic>() : null;
    final securityUnavailable = secMap == null;

    var severityCounts = <String, int>{};
    int? findingCount;
    final topRules = <String>[];
    if (secMap != null) {
      final findings = secMap['findings'];
      final list = findings is List ? findings : const [];
      findingCount = secMap['findingCount'] is int
          ? secMap['findingCount'] as int
          : list.length;
      final rawCounts = secMap['severityCounts'];
      if (rawCounts is Map) {
        for (final entry in rawCounts.entries) {
          if (entry.value is int) {
            severityCounts[entry.key.toString()] = entry.value as int;
          }
        }
      } else {
        for (final item in list) {
          if (item is! Map) continue;
          final sev = (item['severity'] ?? '').toString();
          severityCounts[sev] = (severityCounts[sev] ?? 0) + 1;
        }
      }
      // 按严重度排序后取前 3 条不重复规则 id。
      final sorted = [
        for (final item in list)
          if (item is Map) item.cast<String, dynamic>(),
      ]..sort((a, b) {
          final ra = _severityRank((a['severity'] ?? '').toString());
          final rb = _severityRank((b['severity'] ?? '').toString());
          if (ra != rb) return ra.compareTo(rb);
          return (a['ruleId'] ?? '').toString().compareTo(
                (b['ruleId'] ?? '').toString(),
              );
        });
      for (final finding in sorted) {
        final rule = (finding['ruleId'] ?? '').toString();
        if (rule.isEmpty || topRules.contains(rule)) continue;
        topRules.add(rule);
        if (topRules.length >= 3) break;
      }
    }

    return BatchSummary(
      path: path,
      fileName: p.basename(path),
      fileSize: fileMap['size'] is int ? fileMap['size'] as int : 0,
      platform: (json['platform'] ?? 'unknown').toString(),
      archiveType: json['archiveType']?.toString(),
      appName: (pkgMap['label'] ?? pkgMap['displayName'])?.toString(),
      packageId: pkgMap['name']?.toString(),
      versionName: pkgMap['versionName']?.toString(),
      signerSha256: signerSha256,
      signerSubject: signerSubject,
      findingCount: findingCount,
      severityCounts: severityCounts,
      securityUnavailable: securityUnavailable,
      topRules: topRules,
      elapsedMs: elapsedMs,
    );
  }

  factory BatchSummary.failed(String path, String error) => BatchSummary(
        path: path,
        fileName: p.basename(path),
        fileSize: 0,
        platform: 'unknown',
        archiveType: null,
        securityUnavailable: true,
        error: error,
      );

  static int _severityRank(String severity) => switch (severity) {
        'p0' => 0,
        'p1' => 1,
        'p2' => 2,
        'p3' => 3,
        'info' => 4,
        'unknown' => 5,
        _ => 6,
      };
}

class _BatchWorkerRequest {
  final String path;
  final SendPort reply;

  const _BatchWorkerRequest(this.path, this.reply);
}

/// worker isolate 入口（顶层函数，避免闭包捕获调用方作用域）。
void _batchWorkerEntry(_BatchWorkerRequest request) async {
  try {
    final outcome = await HeadlessAnalyzer.analyze(request.path);
    request.reply.send([true, outcome?.json]);
  } catch (error) {
    request.reply.send([false, '$error']);
  }
}

class _ActiveJob {
  final Isolate isolate;
  final ReceivePort port;
  final Completer<List<Object?>?> completer;

  _ActiveJob(this.isolate, this.port, this.completer);
}

/// 批量分析执行器：限制并发、支持取消（终止当前 worker isolate）。
///
/// 默认并发 1：无头分析本身是 CPU + IO 密集的，并发 2 在 Windows 上只会让每个
/// 包都变慢（历史日志里多包并发时单包从 2 s 涨到 16 s）。需要时可调大。
class BatchAnalysisRunner {
  BatchAnalysisRunner({
    this.concurrency = 1,
    this.analyzer,
  });

  final int concurrency;

  /// 测试注入：返回与 `AnalysisOutcome.json` 同构的 map；生产为 null 走 isolate。
  final Future<Map<String, dynamic>?> Function(String path)? analyzer;

  final List<_ActiveJob> _jobs = [];
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  /// 取消：终止当前正在跑的 worker，队列中的项标记为 cancelled。
  void cancel() {
    _cancelled = true;
    for (final job in List<_ActiveJob>.of(_jobs)) {
      job.isolate.kill(priority: Isolate.immediate);
      if (!job.completer.isCompleted) job.completer.complete(null);
      job.port.close();
    }
    _jobs.clear();
  }

  Future<void> run(
    List<BatchItem> items, {
    required void Function() onChanged,
  }) async {
    _cancelled = false;
    var next = 0;

    Future<void> worker() async {
      while (true) {
        if (_cancelled) return;
        if (next >= items.length) return;
        final index = next++;
        final item = items[index];
        item.state = BatchItemState.running;
        onChanged();
        final sw = Stopwatch()..start();
        Map<String, dynamic>? json;
        String? error;
        try {
          json = analyzer != null
              ? await analyzer!(item.path)
              : await _runInIsolate(item.path);
          if (json == null && !_cancelled) error = '没有产出结果';
        } catch (e) {
          if (!_cancelled) error = '$e';
        }
        if (_cancelled) {
          item.state = BatchItemState.cancelled;
          onChanged();
          return;
        }
        if (error != null) {
          item.state = BatchItemState.failed;
          item.error = error;
          item.summary = BatchSummary.failed(item.path, error);
        } else {
          item.state = BatchItemState.done;
          item.summary = BatchSummary.fromOutcome(
            json!,
            path: item.path,
            elapsedMs: sw.elapsedMilliseconds,
          );
        }
        onChanged();
      }
    }

    final count = concurrency < 1 ? 1 : concurrency;
    await Future.wait([for (var i = 0; i < count; i++) worker()]);
    if (_cancelled) {
      var changed = false;
      for (final item in items) {
        if (item.state == BatchItemState.queued) {
          item.state = BatchItemState.cancelled;
          changed = true;
        }
      }
      if (changed) onChanged();
    }
  }

  Future<Map<String, dynamic>?> _runInIsolate(String path) async {
    final port = ReceivePort();
    final completer = Completer<List<Object?>?>();
    final sub = port.listen((message) {
      if (!completer.isCompleted) {
        completer.complete(
          message is List ? message.cast<Object?>() : null,
        );
      }
    });
    Isolate? isolate;
    try {
      isolate = await Isolate.spawn(
        _batchWorkerEntry,
        _BatchWorkerRequest(path, port.sendPort),
      );
      final job = _ActiveJob(isolate, port, completer);
      _jobs.add(job);
      final message = await completer.future;
      if (message == null) return null;
      final ok = message.isNotEmpty && message[0] == true;
      if (!ok) {
        throw StateError(
          message.length > 1 ? '${message[1]}' : 'worker 失败',
        );
      }
      final payload = message.length > 1 ? message[1] : null;
      return payload is Map ? payload.cast<String, dynamic>() : null;
    } finally {
      await sub.cancel();
      if (isolate != null) {
        _jobs.removeWhere((job) => job.isolate == isolate);
      }
      port.close();
    }
  }
}

/// 把汇总导出为 CSV（UTF-8 BOM，方便 Windows Excel 直接打开）。
String batchSummaryToCsv(List<BatchSummary> rows) {
  String esc(String? value) {
    final text = value ?? '';
    if (text.contains(',') || text.contains('"') || text.contains('\n')) {
      return '"${text.replaceAll('"', '""')}"';
    }
    return text;
  }

  final sb = StringBuffer('\uFEFF');
  sb.writeln(
    'file,platform,package,app_name,version,signer_sha256,'
    'p0,p1,p2,p3,info,unknown,security_status,error',
  );
  for (final row in rows) {
    sb.writeln([
      esc(row.fileName),
      esc(row.platform),
      esc(row.packageId),
      esc(row.appName),
      esc(row.versionName),
      esc(row.signerSha256),
      row.countOf('p0'),
      row.countOf('p1'),
      row.countOf('p2'),
      row.countOf('p3'),
      row.countOf('info'),
      row.countOf('unknown'),
      row.securityUnavailable ? 'not_audited' : 'audited',
      esc(row.error),
    ].join(','));
  }
  return sb.toString();
}

/// 汇总导出为 JSON。
String batchSummaryToJson(
  List<BatchSummary> rows, {
  required DateTime generatedAt,
}) {
  return const JsonEncoder.withIndent('  ').convert({
    'schema': 'appinfotool.batch.v1',
    'generatedAt': generatedAt.toUtc().toIso8601String(),
    'items': [
      for (final row in rows)
        {
          'file': row.fileName,
          'path': row.path,
          'size': row.fileSize,
          'platform': row.platform,
          'package': row.packageId,
          'appName': row.appName,
          'versionName': row.versionName,
          'signerSha256': row.signerSha256,
          'signerSubject': row.signerSubject,
          'findingCount': row.findingCount,
          'severityCounts': row.severityCounts,
          'securityUnavailable': row.securityUnavailable,
          'topRules': row.topRules,
          'elapsedMs': row.elapsedMs,
          'error': row.error,
        },
    ],
  });
}

/// 汇总导出为自包含 HTML（离线可打开）。
String batchSummaryToHtml(
  List<BatchSummary> rows, {
  required DateTime generatedAt,
}) {
  String esc(String? value) => (value ?? '')
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  final sb = StringBuffer()
    ..writeln('<!DOCTYPE html><html><head><meta charset="utf-8">')
    ..writeln('<title>AppInfoTool Batch Report</title>')
    ..writeln('<style>body{font-family:system-ui,sans-serif;margin:24px}'
        'table{border-collapse:collapse;width:100%;font-size:13px}'
        'th,td{border:1px solid #d0d5dd;padding:6px 8px;text-align:left}'
        'th{background:#f2f4f7}.p0{color:#b42318;font-weight:700}'
        '.p1{color:#b54708;font-weight:600}.muted{color:#667085}</style>')
    ..writeln('</head><body>')
    ..writeln('<h1>AppInfoTool 批量分析汇总</h1>')
    ..writeln('<p class="muted">生成时间：${esc(generatedAt.toIso8601String())}'
        ' · 共 ${rows.length} 项</p>')
    ..writeln('<table><thead><tr>'
        '<th>文件</th><th>平台</th><th>包名</th><th>版本</th>'
        '<th>签名 SHA-256</th><th>P0</th><th>P1</th><th>P2</th><th>P3</th>'
        '<th>状态</th></tr></thead><tbody>');
  for (final row in rows) {
    final status = row.error != null
        ? '失败：${esc(row.error)}'
        : row.securityUnavailable
            ? '未审计'
            : '已审计';
    sb.writeln('<tr>'
        '<td>${esc(row.fileName)}</td>'
        '<td>${esc(row.platform)}</td>'
        '<td>${esc(row.packageId)}</td>'
        '<td>${esc(row.versionName)}</td>'
        '<td>${esc(row.signerSha256)}</td>'
        '<td class="p0">${row.countOf('p0')}</td>'
        '<td class="p1">${row.countOf('p1')}</td>'
        '<td>${row.countOf('p2')}</td>'
        '<td>${row.countOf('p3')}</td>'
        '<td>${esc(status)}</td>'
        '</tr>');
  }
  sb.writeln('</tbody></table></body></html>');
  return sb.toString();
}
