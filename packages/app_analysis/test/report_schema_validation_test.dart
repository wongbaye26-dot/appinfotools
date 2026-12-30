// CLI 报告也要通过 v16 契约的实例校验（additionalProperties:false 之后）。
//
// 用真实夹具走一遍 HeadlessAnalyzer → buildGuiAlignedReport，避免合成输入
// 漏掉「真实解析才会出现的键」；合成输入只用来覆盖夹具跑不到的选项
// （--secrets / --vuln / 有命中的 libraries）。
import 'dart:convert';
import 'dart:io';

import 'package:analysis_model/schema_validation.dart';
import 'package:app_analysis/app_analysis.dart';
import 'package:test/test.dart';

Map<String, dynamic> _schema() =>
    jsonDecode(
          File(
            '../../docs/contracts/analysis-report-v16.schema.json',
          ).readAsStringSync(),
        )
        as Map<String, dynamic>;

/// 最小 CLI 结果；按需覆盖字段，最后走 `buildGuiAlignedReport`。
Map<String, dynamic> _cli([Map<String, dynamic> overrides = const {}]) => {
  'schema': 'appinfotool.cli.v1',
  'generatedAt': '2026-11-29T00:00:00.000Z',
  'file': {'path': '/tmp/a.apk', 'size': 10, 'sha256': 'ab' * 32},
  'platform': 'android',
  'archiveType': 'APK',
  'package': {
    'name': 'com.example',
    'displayName': 'Example',
    'versionName': '1.0',
    'versionCode': 1,
  },
  'permissions': <String>[],
  'components': <Object>[],
  'security': {
    'findingCount': 0,
    'severityCounts': <String, int>{},
    'findings': <Object>[],
    'coverage': <Object>[],
    'limitations': <String>[],
  },
  'libraries': {'dataVersion': 50, 'identifiedSdkCount': 0},
  'limitations': <Object>[],
  ...overrides,
};

void main() {
  test('真实夹具的 CLI 报告通过 v16 契约', () async {
    final outcome = await HeadlessAnalyzer.analyze(
      '../../test/fixtures/apk/icon-png.apk',
    );
    expect(outcome, isNotNull);
    final report = buildGuiAlignedReport(outcome!.json);

    final violations = validateJsonSchema(report, _schema());
    expect(violations, isEmpty, reason: violations.take(10).join('\n'));
  });

  test('带规则（libraries 非空）的 CLI 报告也通过 v16 契约', () async {
    final outcome = await HeadlessAnalyzer.analyze(
      '../../test/fixtures/apk/icon-png.apk',
      rulesPath: '../../assets/libchecker/libchecker_v5.json',
    );
    expect(outcome, isNotNull);
    final report = buildGuiAlignedReport(outcome!.json);
    final libraries = report['libraries'] as Map<String, dynamic>;
    // CLI 原始键 `identifiedSdks` → GUI 契约键 `identifiedSdkCount`。
    expect(libraries.containsKey('identifiedSdkCount'), isTrue);
    expect(libraries.containsKey('identifiedSdks'), isFalse);

    final violations = validateJsonSchema(report, _schema());
    expect(violations, isEmpty, reason: violations.take(10).join('\n'));
  });

  test('libraries 组条目映射为 GUI 形状：count 去掉、hits 保留', () {
    final report = buildGuiAlignedReport(
      _cli({
        'libraries': {
          'dataVersion': 50,
          'identifiedSdks': 1,
          'kotlin': true,
          'compose': false,
          'native': <Object>[],
          'components': [
            {
              'label': 'ACRA',
              'iconId': null,
              'ruleId': 1549,
              'count': 1,
              'hits': [
                {
                  'name': 'org.acra.ACRA',
                  'source': 'exact',
                  'abis': <String>[],
                  'sizeBytes': 0,
                },
              ],
            },
          ],
          'dex': <Object>[],
        },
      }),
    );
    final libraries = report['libraries'] as Map<String, dynamic>;
    expect(libraries['identifiedSdkCount'], 1);
    expect(libraries['kotlin'], isTrue);
    expect(libraries['compose'], isFalse);
    final group = (libraries['components'] as List).single as Map;
    expect(group['label'], 'ACRA');
    expect(group['ruleId'], 1549);
    expect(
      group.containsKey('count'),
      isFalse,
      reason: 'count 是 CLI 额外字段，不进对齐报告',
    );
    expect(group['hits'], hasLength(1));
    expect(
      (group['hits'] as List).single,
      containsPair('name', 'org.acra.ACRA'),
    );

    final violations = validateJsonSchema(report, _schema());
    expect(violations, isEmpty, reason: violations.take(10).join('\n'));
  });

  test('security 为 null（如 AAB）的 CLI 报告也通过 v16 契约，不把「没查」写成「没有」', () {
    final report = buildGuiAlignedReport(_cli({'security': null}));
    expect(report['security'], isNull);
    expect(report['findings'], isEmpty);
    expect(report['coverage'], {'hasGaps': true, 'entries': <Object>[]});
    final limitations = report['limitations'] as List;
    expect(
      limitations.any(
        (item) => item is Map && item['code'] == 'report.security_not_analyzed',
      ),
      isTrue,
    );
    final violations = validateJsonSchema(report, _schema());
    expect(violations, isEmpty, reason: violations.take(10).join('\n'));
  });

  test('带 --secrets / --vuln 的 CLI 报告也通过 v16 契约', () {
    final report = buildGuiAlignedReport(
      _cli({
        'secrets': {
          'scanner': 'regex',
          'scannedEntries': 1,
          'scannedBytes': 10,
          'skippedByBudget': 0,
          'matchCount': 1,
          'matches': [
            {
              'id': 'm1',
              'ruleId': 'githubToken',
              'kind': 'githubToken',
              'confidence': 'high',
              'redactedValue': 'ghp_…abcd',
              'valueSha256': 'ff',
              'location': 'assets/config.json',
              'context': 'token=***',
              'extractorId': 'regex',
            },
          ],
        },
        'vulnerabilities': {
          'database': {'source': 'osv', 'entries': 1, 'enrichmentEntries': 0},
          'componentCount': 1,
          'hits': [
            {
              'id': 'OSV-1',
              'severity': 'high',
              'coordinate': 'x@1',
              'summary': 's',
            },
          ],
        },
      }),
    );

    expect(report['secrets'], isA<List>());
    final violations = validateJsonSchema(report, _schema());
    expect(violations, isEmpty, reason: violations.take(10).join('\n'));
  });
}
