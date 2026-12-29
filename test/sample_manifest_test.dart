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
