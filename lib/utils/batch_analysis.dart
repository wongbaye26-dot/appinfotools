import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:app_analysis/app_analysis.dart';
import 'package:path/path.dart' as p;

import '../gen/strings.g.dart';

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

/// 同源聚类的一组包（按相同签名证书 / 相同包名合并）。
///
/// 这是**静态线索分组**，不是「同一来源」的证明：相同证书通常意味着同一
/// 签名者，相同包名意味着同一应用的不同版本；但也可能是重打包或巧合。
class BatchCluster {
  /// 组内成员（保持输入顺序）。
  final List<BatchSummary> items;

  /// 组内**所有**成员都有相同非空签名证书时的 SHA-256；否则为 null。
  final String? sharedSignerSha256;

  /// 组内**所有**成员都有相同非空包名时的包名；否则为 null。
  final String? sharedPackageId;

  /// 组内出现过的不同签名证书（去重，按出现顺序）。
  final List<String> signerSha256s;

  /// 组内出现过的不同包名（去重，按出现顺序）。
  final List<String> packageIds;

  const BatchCluster({
    required this.items,
    this.sharedSignerSha256,
    this.sharedPackageId,
    required this.signerSha256s,
    required this.packageIds,
  });

  /// 是否全员共享同一签名证书。
  bool get sharedSigner => sharedSignerSha256 != null;

  /// 是否全员共享同一包名。
  bool get sharedPackage => sharedPackageId != null;

  /// 组内出现多个签名证书 —— 同包名不同签名可能是重打包 / 换签。
  bool get mixedSigners => signerSha256s.length > 1;

  /// 组内出现多个包名 —— 同一签名者下的多个应用。
  bool get multiplePackages => packageIds.length > 1;
}

/// 批量结果的同源聚类结果。
class BatchClustering {
  /// 成员数 >= 2 的组（按成员数降序、再按首个文件名升序）。
  final List<BatchCluster> clusters;

  /// 未能归组的单个包（保持输入顺序）。
  final List<BatchSummary> unclustered;

  const BatchClustering({
    required this.clusters,
    required this.unclustered,
  });

  bool get isEmpty => clusters.isEmpty;

  /// 被分进组的包总数。
  int get clusteredCount =>
      clusters.fold<int>(0, (sum, cluster) => sum + cluster.items.length);
}

/// 按「同签名证书 / 同包名」把批量结果聚类（并查集，传递闭包）。
///
/// - 相同非空 `signerSha256` 的项合并；相同非空 `packageId` 的项合并。
/// - 传递闭包：A 与 B 同证书、B 与 C 同包名，则三者同组。
/// - 没有签名也没有包名的项（失败项、部分格式）不参与聚类，进入
///   [BatchClustering.unclustered]。
BatchClustering clusterBatchSummaries(List<BatchSummary> rows) {
  final parent = List<int>.generate(rows.length, (i) => i);

  int find(int x) {
    var root = x;
    while (parent[root] != root) {
      root = parent[root];
    }
    var current = x;
    while (parent[current] != root) {
      final next = parent[current];
      parent[current] = root;
      current = next;
    }
    return root;
  }

  void union(int a, int b) {
    final ra = find(a);
    final rb = find(b);
    if (ra == rb) return;
    // 较小下标当根，保证根与顺序稳定。
    if (ra < rb) {
      parent[rb] = ra;
    } else {
      parent[ra] = rb;
    }
  }

  final firstBySigner = <String, int>{};
  final firstByPackage = <String, int>{};
  for (var i = 0; i < rows.length; i++) {
    final signer = rows[i].signerSha256;
    if (signer != null && signer.isNotEmpty) {
      final first = firstBySigner[signer];
      if (first == null) {
        firstBySigner[signer] = i;
      } else {
        union(first, i);
      }
    }
    final packageId = rows[i].packageId;
    if (packageId != null && packageId.isNotEmpty) {
      final first = firstByPackage[packageId];
      if (first == null) {
        firstByPackage[packageId] = i;
      } else {
        union(first, i);
      }
    }
  }

  final groups = <int, List<int>>{};
  for (var i = 0; i < rows.length; i++) {
    groups.putIfAbsent(find(i), () => []).add(i);
  }

  final clusters = <BatchCluster>[];
  final unclustered = <BatchSummary>[];
  final roots = groups.keys.toList()..sort();
  for (final root in roots) {
    final indices = groups[root]!;
    if (indices.length < 2) {
      unclustered.add(rows[indices.single]);
      continue;
    }
    final items = [for (final i in indices) rows[i]];
    final signers = <String>[];
    final packages = <String>[];
    for (final item in items) {
      final signer = item.signerSha256;
      if (signer != null && signer.isNotEmpty && !signers.contains(signer)) {
        signers.add(signer);
      }
      final packageId = item.packageId;
      if (packageId != null &&
          packageId.isNotEmpty &&
          !packages.contains(packageId)) {
        packages.add(packageId);
      }
    }
    String? sharedSigner;
    if (signers.length == 1 &&
        items.every((item) => item.signerSha256 == signers.single)) {
      sharedSigner = signers.single;
    }
    String? sharedPackage;
    if (packages.length == 1 &&
        items.every((item) => item.packageId == packages.single)) {
      sharedPackage = packages.single;
    }
    clusters.add(
      BatchCluster(
        items: List<BatchSummary>.unmodifiable(items),
        sharedSignerSha256: sharedSigner,
        sharedPackageId: sharedPackage,
        signerSha256s: List<String>.unmodifiable(signers),
        packageIds: List<String>.unmodifiable(packages),
      ),
    );
  }

  clusters.sort((a, b) {
    final bySize = b.items.length.compareTo(a.items.length);
    if (bySize != 0) return bySize;
    final byName = a.items.first.fileName.compareTo(b.items.first.fileName);
    if (byName != 0) return byName;
    return a.items.first.path.compareTo(b.items.first.path);
  });

  return BatchClustering(
    clusters: List<BatchCluster>.unmodifiable(clusters),
    unclustered: List<BatchSummary>.unmodifiable(unclustered),
  );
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
///
/// 末尾的 `cluster` 列是同源聚类组号（1 起），未归组为空。
String batchSummaryToCsv(List<BatchSummary> rows) {
  String esc(String? value) {
    final text = value ?? '';
    if (text.contains(',') || text.contains('"') || text.contains('\n')) {
      return '"${text.replaceAll('"', '""')}"';
    }
    return text;
  }

  final clusterIds = _clusterIdsByPath(rows);
  final sb = StringBuffer('\uFEFF');
  sb.writeln(
    'file,platform,package,app_name,version,signer_sha256,'
    'p0,p1,p2,p3,info,unknown,security_status,error,cluster',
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
      clusterIds[row.path] ?? '',
    ].join(','));
  }
  return sb.toString();
}

Map<String, int> _clusterIdsByPath(List<BatchSummary> rows) {
  final clustering = clusterBatchSummaries(rows);
  final ids = <String, int>{};
  for (var i = 0; i < clustering.clusters.length; i++) {
    for (final item in clustering.clusters[i].items) {
      ids[item.path] = i + 1;
    }
  }
  return ids;
}

/// 汇总导出为 JSON。
///
/// `clusters` 为同源聚类（按签名证书 / 包名）；每项的 `clusterId` 指向它，
/// 未归组为 null。
String batchSummaryToJson(
  List<BatchSummary> rows, {
  required DateTime generatedAt,
}) {
  final clustering = clusterBatchSummaries(rows);
  final clusterIds = _clusterIdsByPath(rows);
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
          'clusterId': clusterIds[row.path],
        },
    ],
    'clusters': [
      for (var i = 0; i < clustering.clusters.length; i++)
        {
          'id': i + 1,
          'sharedSignerSha256': clustering.clusters[i].sharedSignerSha256,
          'sharedPackageId': clustering.clusters[i].sharedPackageId,
          'signers': clustering.clusters[i].signerSha256s,
          'packageIds': clustering.clusters[i].packageIds,
          'paths': [
            for (final item in clustering.clusters[i].items) item.path,
          ],
        },
    ],
  });
}

/// 汇总导出为自包含 HTML（离线可打开）。
///
/// 标题、表头、状态与聚类说明走 [t] 的 i18n 文案，`<html lang>` 跟随语言包；
/// 所有字段（含本地化模板里的错误文本）都经 HTML 转义。
String batchSummaryToHtml(
  List<BatchSummary> rows, {
  required DateTime generatedAt,
  required Translations t,
}) {
  String esc(String? value) => (value ?? '')
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  final clustering = clusterBatchSummaries(rows);
  final clusterIds = _clusterIdsByPath(rows);
  final time = generatedAt.toIso8601String();
  // 平台列：JSON/CSV 里是枚举名（`android` / `ios`），HTML 里给人读成
  // `Android` / `iOS`（与单包 HTML 报告、详情页同一份文案）；未知值原样保留。
  String platformLabel(String value) => switch (value) {
        'android' => t.file_info.platform_android,
        'ios' => t.file_info.platform_ios,
        _ => value,
      };
  final summary = clustering.clusters.isEmpty
      ? t.batch.html_summary(time: time, count: rows.length)
      : t.batch.html_summary_clusters(
          time: time,
          count: rows.length,
          clusters: clustering.clusters.length,
        );

  final sb = StringBuffer()
    ..writeln('<!DOCTYPE html><html lang="${esc(t.$meta.locale.languageTag)}">'
        '<head><meta charset="utf-8">')
    ..writeln('<title>${esc(t.batch.html_title)}</title>')
    ..writeln('<style>body{font-family:system-ui,sans-serif;margin:24px}'
        'table{border-collapse:collapse;width:100%;font-size:13px}'
        'th,td{border:1px solid #d0d5dd;padding:6px 8px;text-align:left}'
        'th{background:#f2f4f7}.p0{color:#b42318;font-weight:700}'
        '.p1{color:#b54708;font-weight:600}.muted{color:#667085}</style>')
    ..writeln('</head><body>')
    ..writeln('<h1>${esc(t.batch.html_title)}</h1>')
    ..writeln('<p class="muted">${esc(summary)}</p>')
    ..writeln('<table><thead><tr>'
        '<th>${esc(t.batch.column_file)}</th>'
        '<th>${esc(t.batch.column_platform)}</th>'
        '<th>${esc(t.batch.column_package)}</th>'
        '<th>${esc(t.batch.column_version)}</th>'
        '<th>${esc(t.batch.column_signer)}</th>'
        '<th>P0</th><th>P1</th><th>P2</th><th>P3</th>'
        '<th>${esc(t.batch.column_status)}</th>'
        '<th>${esc(t.batch.column_cluster)}</th>'
        '</tr></thead><tbody>');
  for (final row in rows) {
    final status = row.error != null
        ? t.batch.html_status_failed(error: row.error!)
        : row.securityUnavailable
            ? t.batch.security_unavailable
            : t.batch.html_status_audited;
    final clusterId = clusterIds[row.path];
    sb.writeln('<tr>'
        '<td>${esc(row.fileName)}</td>'
        '<td>${esc(platformLabel(row.platform))}</td>'
        '<td>${esc(row.packageId)}</td>'
        '<td>${esc(row.versionName)}</td>'
        '<td>${esc(row.signerSha256)}</td>'
        '<td class="p0">${row.countOf('p0')}</td>'
        '<td class="p1">${row.countOf('p1')}</td>'
        '<td>${row.countOf('p2')}</td>'
        '<td>${row.countOf('p3')}</td>'
        '<td>${esc(status)}</td>'
        '<td>${clusterId == null ? '—' : '#$clusterId'}</td>'
        '</tr>');
  }
  sb.writeln('</tbody></table></body></html>');
  return sb.toString();
}
