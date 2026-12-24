import 'dart:async';
import 'dart:convert';

import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/utils/batch_analysis.dart';
import 'package:flutter_test/flutter_test.dart';

/// 语言包是 deferred（懒加载）的：必须 await `setLocaleRaw` 再取 `t`。
Future<Translations> _useLocale(String raw) async {
  await LocaleSettings.setLocaleRaw(raw);
  return t;
}

String _esc(String s) => const HtmlEscape().convert(s);

Map<String, dynamic> _androidOutcome({
  List<Map<String, dynamic>> findings = const [],
}) =>
    {
      'platform': 'android',
      'archiveType': 'APK',
      'file': {'size': 123456, 'path': '/tmp/a.apk'},
      'package': {
        'name': 'com.example.demo',
        'label': 'Demo',
        'versionName': '1.2.3',
      },
      'signature': {
        'certificates': [
          {'sha256': 'ab' * 32, 'subject': 'CN=Demo'},
        ],
      },
      'security': {
        'findingCount': findings.length,
        'severityCounts': {
          for (final f in findings) f['severity']: 1,
        },
        'findings': findings,
      },
    };

void main() {
  group('BatchSummary', () {
    test('解析 Android 输出：包信息、签名、严重度', () {
      final summary = BatchSummary.fromOutcome(
        _androidOutcome(findings: [
          {'ruleId': 'R1', 'severity': 'p1'},
          {'ruleId': 'R2', 'severity': 'p0'},
        ]),
        path: '/tmp/a.apk',
        elapsedMs: 42,
      );
      expect(summary.fileName, 'a.apk');
      expect(summary.fileSize, 123456);
      expect(summary.platform, 'android');
      expect(summary.archiveType, 'APK');
      expect(summary.packageId, 'com.example.demo');
      expect(summary.appName, 'Demo');
      expect(summary.versionName, '1.2.3');
      expect(summary.signerSha256, 'ab' * 32);
      expect(summary.signerSubject, 'CN=Demo');
      expect(summary.findingCount, 2);
      expect(summary.countOf('p0'), 1);
      expect(summary.countOf('p1'), 1);
      expect(summary.hasRisk, isTrue);
      expect(summary.topRules, ['R2', 'R1']);
      expect(summary.elapsedMs, 42);
    });

    test('security 缺失（AAB/IPA）是「未审计」，不是 0 条发现', () {
      final summary = BatchSummary.fromOutcome(
        {
          'platform': 'android',
          'archiveType': 'AAB',
          'file': {'size': 10},
          'package': {'name': 'com.aab', 'versionName': '1.0'},
          'security': null,
        },
        path: '/tmp/a.aab',
        elapsedMs: 5,
      );
      expect(summary.securityUnavailable, isTrue);
      expect(summary.findingCount, isNull);
      expect(summary.countOf('p0'), 0);
      expect(summary.hasRisk, isFalse);
    });

    test('失败项保留错误信息', () {
      final summary = BatchSummary.failed('/tmp/bad.apk', '文件损坏');
      expect(summary.error, '文件损坏');
      expect(summary.securityUnavailable, isTrue);
      expect(summary.fileName, 'bad.apk');
    });
  });

  group('BatchAnalysisRunner', () {
    test('按顺序完成，失败不阻断后续项', () async {
      final items = [
        BatchItem(path: '/tmp/a.apk'),
        BatchItem(path: '/tmp/b.apk'),
        BatchItem(path: '/tmp/c.apk'),
      ];
      var changes = 0;
      final runner = BatchAnalysisRunner(
        analyzer: (path) async {
          if (path.endsWith('b.apk')) throw StateError('bad');
          return _androidOutcome();
        },
      );
      await runner.run(items, onChanged: () => changes++);
      expect(items[0].state, BatchItemState.done);
      expect(items[1].state, BatchItemState.failed);
      expect(items[1].error, contains('bad'));
      expect(items[2].state, BatchItemState.done);
      expect(items.every((item) => item.summary != null), isTrue);
      expect(changes, greaterThanOrEqualTo(6));
    });

    test('并发默认 1：同一时间只跑一个', () async {
      var active = 0;
      var maxActive = 0;
      final runner = BatchAnalysisRunner(
        analyzer: (path) async {
          active++;
          if (active > maxActive) maxActive = active;
          await Future<void>.delayed(const Duration(milliseconds: 5));
          active--;
          return _androidOutcome();
        },
      );
      final items = [
        for (var i = 0; i < 4; i++) BatchItem(path: '/tmp/$i.apk'),
      ];
      await runner.run(items, onChanged: () {});
      expect(maxActive, 1);
      expect(items.every((item) => item.state == BatchItemState.done), isTrue);
    });

    test('真实 isolate 路径：夹具 APK 产出汇总', () async {
      final items = [BatchItem(path: 'test/fixtures/apk/icon-png.apk')];
      final runner = BatchAnalysisRunner();
      await runner.run(items, onChanged: () {});
      expect(items.single.state, BatchItemState.done);
      final summary = items.single.summary!;
      expect(summary.packageId, isNotNull);
      expect(summary.securityUnavailable, isFalse);
    });

    test('取消后当前项与队列项都标记为 cancelled', () async {
      final gate = Completer<Map<String, dynamic>?>();
      final runner = BatchAnalysisRunner(
        analyzer: (path) => gate.future,
      );
      final items = [
        BatchItem(path: '/tmp/a.apk'),
        BatchItem(path: '/tmp/b.apk'),
      ];
      final run = runner.run(items, onChanged: () {});
      await Future<void>.delayed(Duration.zero);
      expect(items[0].state, BatchItemState.running);
      runner.cancel();
      gate.complete(null);
      await run;
      expect(items[0].state, BatchItemState.cancelled);
      expect(items[1].state, BatchItemState.cancelled);
    });
  });

  group('导出', () {
    final rows = [
      BatchSummary.fromOutcome(
        _androidOutcome(findings: [
          {'ruleId': 'R1', 'severity': 'p0'},
        ]),
        path: '/tmp/a, "quoted".apk',
        elapsedMs: 10,
      ),
    ];

    test('CSV 转义逗号与引号，带 BOM 和表头', () {
      final csv = batchSummaryToCsv(rows);
      expect(csv.startsWith('\uFEFFfile,platform'), isTrue);
      expect(csv, contains('"a, ""quoted"".apk"'));
      expect(csv, contains('com.example.demo'));
      expect(csv, contains(',1,0,0,0,0,0,audited,'));
    });

    test('JSON 含 schema 与逐项结果', () {
      final json = batchSummaryToJson(rows, generatedAt: DateTime.utc(2026));
      final decoded = jsonDecode(json) as Map<String, dynamic>;
      expect(decoded['schema'], 'appinfotool.batch.v1');
      final item = (decoded['items'] as List).single as Map<String, dynamic>;
      expect(item['package'], 'com.example.demo');
      expect(item['severityCounts'], {'p0': 1});
      expect(item['securityUnavailable'], isFalse);
    });

    test('HTML 转义文件名并展示未审计状态', () async {
      final zh = await _useLocale('zh-CN');
      final html = batchSummaryToHtml(
        [
          BatchSummary.fromOutcome(
            {
              'platform': 'android',
              'archiveType': 'AAB',
              'file': {'size': 1},
              'package': {'name': 'com.<x>'},
              'security': null,
            },
            path: '/tmp/<b>.aab',
            elapsedMs: 1,
          ),
        ],
        generatedAt: DateTime.utc(2026),
        t: zh,
      );
      expect(html, contains('&lt;b&gt;.aab'));
      expect(html, contains('com.&lt;x&gt;'));
      expect(html, contains('未审计'));
      expect(html, contains('<!DOCTYPE html>'));
    });
  });

  group('同源聚类', () {
    BatchSummary make(
      String path, {
      String? packageId,
      String? signer,
    }) =>
        BatchSummary(
          path: path,
          fileName: path.split('/').last,
          fileSize: 1,
          platform: 'android',
          packageId: packageId,
          signerSha256: signer,
          securityUnavailable: true,
        );

    test('同签名不同包名归为一组：同一签名者，多个应用', () {
      final clustering = clusterBatchSummaries([
        make('/tmp/a.apk', packageId: 'com.a', signer: 'sig1'),
        make('/tmp/b.apk', packageId: 'com.b', signer: 'sig1'),
      ]);
      expect(clustering.clusters, hasLength(1));
      final cluster = clustering.clusters.single;
      expect(cluster.items.map((s) => s.fileName), ['a.apk', 'b.apk']);
      expect(cluster.sharedSignerSha256, 'sig1');
      expect(cluster.sharedPackageId, isNull);
      expect(cluster.mixedSigners, isFalse);
      expect(cluster.multiplePackages, isTrue);
      expect(clustering.unclustered, isEmpty);
    });

    test('同包名同签名（多版本）：同时共享签名与包名', () {
      final clustering = clusterBatchSummaries([
        make('/tmp/v1.apk', packageId: 'com.a', signer: 'sig1'),
        make('/tmp/v2.apk', packageId: 'com.a', signer: 'sig1'),
      ]);
      final cluster = clustering.clusters.single;
      expect(cluster.sharedSignerSha256, 'sig1');
      expect(cluster.sharedPackageId, 'com.a');
      expect(cluster.mixedSigners, isFalse);
      expect(cluster.multiplePackages, isFalse);
    });

    test('同包名不同签名：标记 mixedSigners，不声称共享签名', () {
      final clustering = clusterBatchSummaries([
        make('/tmp/orig.apk', packageId: 'com.a', signer: 'sig1'),
        make('/tmp/resigned.apk', packageId: 'com.a', signer: 'sig2'),
      ]);
      final cluster = clustering.clusters.single;
      expect(cluster.sharedPackageId, 'com.a');
      expect(cluster.sharedSignerSha256, isNull);
      expect(cluster.mixedSigners, isTrue);
      expect(cluster.signerSha256s, ['sig1', 'sig2']);
    });

    test('传递闭包：A~B 同证书、B~C 同包名，三者并为一组', () {
      final clustering = clusterBatchSummaries([
        make('/tmp/a.apk', packageId: 'com.a', signer: 'sig1'),
        make('/tmp/b.apk', packageId: 'com.a', signer: 'sig2'),
        make('/tmp/c.apk', packageId: 'com.c', signer: 'sig2'),
      ]);
      expect(clustering.clusters, hasLength(1));
      final cluster = clustering.clusters.single;
      expect(cluster.items, hasLength(3));
      expect(cluster.sharedSignerSha256, isNull);
      expect(cluster.sharedPackageId, isNull);
      expect(cluster.signerSha256s, ['sig1', 'sig2']);
      expect(cluster.packageIds, ['com.a', 'com.c']);
    });

    test('无法归组的项进入 unclustered，顺序与输入一致', () {
      final clustering = clusterBatchSummaries([
        make('/tmp/single.apk', packageId: 'com.solo', signer: 'sig9'),
        BatchSummary.failed('/tmp/bad.apk', 'boom'),
        make('/tmp/a.apk', packageId: 'com.a', signer: 'sig1'),
        make('/tmp/b.apk', packageId: 'com.a', signer: 'sig1'),
      ]);
      expect(clustering.clusters, hasLength(1));
      expect(
        clustering.unclustered.map((s) => s.fileName),
        ['single.apk', 'bad.apk'],
      );
      expect(clustering.clusteredCount, 2);
    });

    test('组按成员数降序、再按首个文件名升序', () {
      final clustering = clusterBatchSummaries([
        make('/tmp/x.apk', packageId: 'com.x', signer: 'sx'),
        make('/tmp/y.apk', packageId: 'com.y', signer: 'sy'),
        make('/tmp/x2.apk', packageId: 'com.x', signer: 'sx'),
        make('/tmp/b.apk', packageId: 'com.z', signer: 'sz'),
        make('/tmp/b2.apk', packageId: 'com.z', signer: 'sz'),
        make('/tmp/b3.apk', packageId: 'com.z', signer: 'sz'),
      ]);
      expect(clustering.clusters, hasLength(2));
      expect(clustering.clusters[0].items.first.fileName, 'b.apk');
      expect(clustering.clusters[0].items, hasLength(3));
      expect(clustering.clusters[1].items.first.fileName, 'x.apk');
    });

    test('导出带上聚类信息：JSON clusters/clusterId、CSV 列、HTML 组号', () async {
      final zh = await _useLocale('zh-CN');
      final rows = [
        make('/tmp/a.apk', packageId: 'com.a', signer: 'sig1'),
        make('/tmp/b.apk', packageId: 'com.a', signer: 'sig1'),
        make('/tmp/c.apk', packageId: 'com.c', signer: 'sig9'),
      ];
      final decoded =
          jsonDecode(batchSummaryToJson(rows, generatedAt: DateTime.utc(2026)))
              as Map<String, dynamic>;
      final clusters = decoded['clusters'] as List;
      expect(clusters, hasLength(1));
      expect((clusters.single as Map)['sharedSignerSha256'], 'sig1');
      final items = decoded['items'] as List;
      expect((items[0] as Map)['clusterId'], 1);
      expect((items[1] as Map)['clusterId'], 1);
      expect((items[2] as Map)['clusterId'], isNull);

      final csv = batchSummaryToCsv(rows);
      expect(csv.split('\n').first.trim(), endsWith(',cluster'));
      expect(csv, contains(',1\n')); // a.apk 的行尾组号
      final html =
          batchSummaryToHtml(rows, generatedAt: DateTime.utc(2026), t: zh);
      expect(html, contains('同源聚类 1 组'));
      expect(html, contains('<td>#1</td>'));
    });
  });

  group('HTML 导出本地化', () {
    final rows = [
      BatchSummary.fromOutcome(
        _androidOutcome(findings: [
          {'ruleId': 'R1', 'severity': 'p0'},
        ]),
        path: '/tmp/a.apk',
        elapsedMs: 1,
      ),
      BatchSummary.fromOutcome(
        {
          'platform': 'ios',
          'archiveType': 'IPA',
          'file': {'size': 1},
          'package': {'name': 'com.b', 'versionName': '2.0'},
          'security': null,
        },
        path: '/tmp/b.ipa',
        elapsedMs: 1,
      ),
      const BatchSummary(
        path: '/tmp/c.apk',
        fileName: 'c.apk',
        fileSize: 1,
        platform: 'android',
        error: 'bad <zip>',
      ),
    ];

    test('英文界面：标题、表头、状态与聚类说明都是英文', () async {
      final en = await _useLocale('en');
      final html =
          batchSummaryToHtml(rows, generatedAt: DateTime.utc(2026), t: en);
      expect(html, contains('<!DOCTYPE html><html lang="en">'));
      expect(html, contains('<title>${_esc(en.batch.html_title)}</title>'));
      expect(html, contains('<th>${_esc(en.batch.column_file)}</th>'));
      expect(html, contains('<th>${_esc(en.batch.column_platform)}</th>'));
      expect(html, contains('<th>${_esc(en.batch.column_package)}</th>'));
      expect(html, contains('<th>${_esc(en.batch.column_version)}</th>'));
      expect(html, contains('<th>${_esc(en.batch.column_signer)}</th>'));
      expect(html, contains('<th>${_esc(en.batch.column_status)}</th>'));
      expect(html, contains('<th>${_esc(en.batch.column_cluster)}</th>'));
      expect(html, contains(en.batch.html_status_audited));
      expect(html, contains(en.batch.security_unavailable));
      // 平台列是 iOS，不是枚举名 ios。
      expect(html, contains('<td>${en.file_info.platform_ios}</td>'));
      expect(html, isNot(contains('<td>ios</td>')));
      expect(html, contains('Failed: bad &lt;zip&gt;'));
      expect(html, isNot(contains('未审计')));
      expect(html, isNot(contains('<th>文件</th>')));
      expect(html, isNot(contains('批量分析汇总')));
    });

    test('中文界面：状态、表头与错误文案本地化，错误仍转义', () async {
      final zh = await _useLocale('zh-CN');
      final html =
          batchSummaryToHtml(rows, generatedAt: DateTime.utc(2026), t: zh);
      expect(html, contains('<html lang="zh-CN">'));
      expect(html, contains('<th>${_esc(zh.batch.column_file)}</th>'));
      expect(html, contains('<th>${_esc(zh.batch.column_cluster)}</th>'));
      expect(html, contains(zh.batch.html_status_audited));
      expect(html, contains(zh.batch.security_unavailable));
      // 平台列是 iOS，不是枚举名 ios。
      expect(html, contains('<td>${zh.file_info.platform_ios}</td>'));
      expect(html, isNot(contains('<td>ios</td>')));
      expect(html, contains('失败：bad &lt;zip&gt;'));
      expect(html, isNot(contains('<zip>')));
      expect(html, isNot(contains('Failed:')));
      expect(html, contains(_esc(zh.batch.html_title)));
    });

    test('聚类说明本地化（有同源组时）', () async {
      final en = await _useLocale('en');
      const paired = [
        BatchSummary(
          path: '/tmp/a.apk',
          fileName: 'a.apk',
          fileSize: 1,
          platform: 'android',
          packageId: 'com.a',
          signerSha256: 'sig1',
        ),
        BatchSummary(
          path: '/tmp/b.apk',
          fileName: 'b.apk',
          fileSize: 1,
          platform: 'android',
          packageId: 'com.a',
          signerSha256: 'sig1',
        ),
      ];
      final html =
          batchSummaryToHtml(paired, generatedAt: DateTime.utc(2026), t: en);
      expect(html, contains('2 item(s)'));
      expect(html, contains('1 origin cluster(s)'));
      expect(html, contains(en.batch.column_cluster));
      expect(html, contains('<td>#1</td>'));
      expect(html, isNot(contains('同源聚类')));
    });

    test('HTML lang 与语言包一致（六语言）', () async {
      final expected = {
        'zh-CN': 'zh-CN',
        'zh-HK': 'zh-HK',
        'zh-TW': 'zh-TW',
        'en': 'en',
        'ja': 'ja',
        'ko': 'ko',
      };
      for (final entry in expected.entries) {
        final tr = await _useLocale(entry.key);
        final html =
            batchSummaryToHtml(rows, generatedAt: DateTime.utc(2026), t: tr);
        expect(html, contains('<html lang="${entry.value}">'),
            reason: '${entry.key} 的 html lang');
        expect(html, contains('<title>${_esc(tr.batch.html_title)}</title>'));
      }
    });
  });
}
