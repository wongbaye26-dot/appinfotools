// 样本清单里的「发现项全量基线」（expectedFindings）解析与比较。
//
// 这里不解析真实包 —— 只钉住清单格式校验与多重集比较逻辑，仓库内
// `test/samples/manifest.json` 自身也在门禁里被加载校验，避免格式写坏
// 到 CI External samples 才报错。

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/sample_manifest.dart';

void main() {
  group('仓库内样本清单', () {
    test('可加载，每个样本都有全量发现项基线且与子集断言自洽', () {
      final manifest = SampleManifest.fromFile('test/samples/manifest.json');
      expect(manifest.samples, isNotEmpty);
      for (final sample in manifest.samples) {
        expect(sample.expectedFindings, isNotEmpty, reason: sample.file);
        final baselineRules =
            sample.expectedFindings.map((f) => f.ruleId).toSet();
        for (final rule in sample.expectedFindingRules) {
          expect(
            baselineRules,
            contains(rule),
            reason: '${sample.file} 的子集断言 $rule 不在全量基线里',
          );
        }
      }
    });

    test('每个样本都有全量覆盖维度基线且与 expectedCoverageIds 自洽', () {
      final manifest = SampleManifest.fromFile('test/samples/manifest.json');
      for (final sample in manifest.samples) {
        expect(sample.expectedCoverage, isNotEmpty, reason: sample.file);
        final baselineIds = sample.expectedCoverage.map((c) => c.id).toSet();
        expect(
          baselineIds.length,
          sample.expectedCoverage.length,
          reason: '${sample.file} 的 expectedCoverage 有重复 id',
        );
        for (final id in sample.expectedCoverageIds) {
          expect(
            baselineIds,
            contains(id),
            reason: '${sample.file} 的子集断言 $id 不在覆盖维度基线里',
          );
        }
      }
    });
  });

  group('ExpectedCoverage 解析', () {
    test('合法条目解析并生成规范化键', () {
      final c = ExpectedCoverage.fromJson(const {
        'id': 'android.dex.strings',
        'status': 'partial',
        'covered': 10,
        'limit': 20,
      });
      expect(c.key, 'android.dex.strings|partial|10|20');
      expect(c.summary, 'partial|10|20');
    });

    test('数量可为 null，非法 status / 非整数数量 / 空 id 都拒绝', () {
      final c = ExpectedCoverage.fromJson(const {
        'id': 'android.manifest',
        'status': 'covered',
        'covered': null,
        'limit': null,
      });
      expect(c.key, 'android.manifest|covered|-|-');
      expect(
        () => ExpectedCoverage.fromJson(const {
          'id': 'android.manifest',
          'status': 'ok',
        }),
        throwsFormatException,
      );
      expect(
        () => ExpectedCoverage.fromJson(const {
          'id': 'android.manifest',
          'status': 'covered',
          'covered': '10',
        }),
        throwsFormatException,
      );
      expect(
        () => ExpectedCoverage.fromJson(const {
          'id': 'android.manifest',
          'status': 'covered',
          'limit': 1.5,
        }),
        throwsFormatException,
      );
      expect(
        () => ExpectedCoverage.fromJson(const {
          'id': '',
          'status': 'covered',
        }),
        throwsFormatException,
      );
    });

    test('样本清单的 expectedCoverage 必须是对象数组，缺省为空列表', () {
      Map<String, dynamic> sample(Object? expectedCoverage) => {
            'file': 'x.apk',
            'kind': 'android',
            'sha256': 'a' * 64,
            if (expectedCoverage != null) 'expectedCoverage': expectedCoverage,
          };
      expect(
        () => ManifestSample.fromJson(sample('android.manifest|covered')),
        throwsFormatException,
      );
      expect(
        () => ManifestSample.fromJson(sample(['android.manifest'])),
        throwsFormatException,
      );
      expect(
        ManifestSample.fromJson(sample(null)).expectedCoverage,
        isEmpty,
      );
    });
  });

  group('compareCoverage（按 id 对齐）', () {
    ExpectedCoverage c(
      String id,
      String status, [
      int? covered,
      int? limit,
    ]) =>
        ExpectedCoverage(
          id: id,
          status: status,
          covered: covered,
          limit: limit,
        );

    test('完全一致（顺序不敏感）返回空差异', () {
      final diff = compareCoverage(
        [c('a', 'covered', 1, 1), c('b', 'partial', 2, 4)],
        [c('b', 'partial', 2, 4), c('a', 'covered', 1, 1)],
      );
      expect(diff.isEmpty, isTrue);
      expect(diff.describe(), isEmpty);
    });

    test('状态变化与数量变化都报 changed', () {
      final diff = compareCoverage(
        [c('a', 'covered', 1, 1), c('b', 'partial', 2, 4)],
        [c('a', 'partial', 1, 1), c('b', 'partial', 3, 4)],
      );
      expect(diff.isEmpty, isFalse);
      expect(diff.missing, isEmpty);
      expect(diff.unexpected, isEmpty);
      expect(diff.changed, [
        'a: 期望 covered|1|1，实际 partial|1|1',
        'b: 期望 partial|2|4，实际 partial|3|4',
      ]);
      expect(diff.describe(), contains('状态或数量变化（2）'));
    });

    test('多出 / 缺失的维度都被列出', () {
      final diff = compareCoverage(
        [c('a', 'covered'), c('b', 'notScanned')],
        [c('a', 'covered'), c('c', 'notApplicable')],
      );
      expect(diff.missing, ['b']);
      expect(diff.unexpected, ['c']);
      expect(diff.changed, isEmpty);
      expect(diff.describe(), contains('基线里有'));
      expect(diff.describe(), contains('实际产出'));
    });
  });

  group('ExpectedFinding 解析', () {
    test('合法条目解析为 ruleId|severity|confidence', () {
      final f = ExpectedFinding.fromJson(const {
        'ruleId': 'ANDROID-RULE-A',
        'severity': 'p2',
        'confidence': 'suspected',
      });
      expect(f.key, 'ANDROID-RULE-A|p2|suspected');
    });

    test('非法 severity / confidence / 缺字段都拒绝', () {
      expect(
        () => ExpectedFinding.fromJson(const {
          'ruleId': 'R',
          'severity': 'high',
          'confidence': 'suspected',
        }),
        throwsFormatException,
      );
      expect(
        () => ExpectedFinding.fromJson(const {
          'ruleId': 'R',
          'severity': 'p1',
          'confidence': 'certain',
        }),
        throwsFormatException,
      );
      expect(
        () => ExpectedFinding.fromJson(const {
          'ruleId': '',
          'severity': 'p1',
          'confidence': 'suspected',
        }),
        throwsFormatException,
      );
    });

    test('样本清单的 expectedFindings 必须是对象数组', () {
      Map<String, dynamic> sample(Object? expectedFindings) => {
            'file': 'x.apk',
            'kind': 'android',
            'sha256': 'a' * 64,
            if (expectedFindings != null) 'expectedFindings': expectedFindings,
          };
      expect(
        () => ManifestSample.fromJson(sample('ANDROID-X|p2')),
        throwsFormatException,
      );
      expect(
        () => ManifestSample.fromJson(sample(['ANDROID-X|p2'])),
        throwsFormatException,
      );
      // 缺省为空列表（向后兼容只写子集断言的旧清单）。
      expect(ManifestSample.fromJson(sample(null)).expectedFindings, isEmpty);
    });
  });

  group('compareFindings（多重集）', () {
    ExpectedFinding e(String ruleId, String severity, String confidence) =>
        ExpectedFinding(
          ruleId: ruleId,
          severity: severity,
          confidence: confidence,
        );

    test('完全一致（顺序不敏感）返回空差异', () {
      final diff = compareFindings(
        [e('A', 'p1', 'suspected'), e('B', 'info', 'confirmed')],
        ['B|info|confirmed', 'A|p1|suspected'],
      );
      expect(diff.isEmpty, isTrue);
      expect(diff.describe(), isEmpty);
    });

    test('等级或置信度变化会同时报 missing 与 unexpected', () {
      final diff = compareFindings(
        [e('ANDROID-RULE-A', 'p2', 'suspected')],
        ['ANDROID-RULE-A|p1|suspected'],
      );
      expect(diff.isEmpty, isFalse);
      expect(diff.missing, ['ANDROID-RULE-A|p2|suspected']);
      expect(diff.unexpected, ['ANDROID-RULE-A|p1|suspected']);
      expect(diff.describe(), contains('基线里有'));
      expect(diff.describe(), contains('实际产出'));
    });

    test('多出 / 缺失的规则都被列出', () {
      final diff = compareFindings(
        [e('A', 'p2', 'suspected'), e('B', 'p3', 'confirmed')],
        ['A|p2|suspected', 'C|info|confirmed'],
      );
      expect(diff.missing, ['B|p3|confirmed']);
      expect(diff.unexpected, ['C|info|confirmed']);
    });

    test('同一规则出现两次按多重集计数', () {
      final diff = compareFindings(
        [e('A', 'p2', 'suspected'), e('A', 'p2', 'suspected')],
        ['A|p2|suspected'],
      );
      expect(diff.missing, ['A|p2|suspected']);
      expect(diff.unexpected, isEmpty);
    });
  });

  test('仓库清单是合法 JSON 且样本条目是对象数组', () {
    final decoded = jsonDecode(
      File('test/samples/manifest.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(decoded['samples'], isA<List>());
  });
}
