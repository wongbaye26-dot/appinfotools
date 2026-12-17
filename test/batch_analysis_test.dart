import 'dart:async';
import 'dart:convert';

import 'package:apk_info_tool/utils/batch_analysis.dart';
import 'package:flutter_test/flutter_test.dart';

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

    test('HTML 转义文件名并展示未审计状态', () {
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
      );
      expect(html, contains('&lt;b&gt;.aab'));
      expect(html, contains('com.&lt;x&gt;'));
      expect(html, contains('未审计'));
      expect(html, contains('<!DOCTYPE html>'));
    });
  });
}
