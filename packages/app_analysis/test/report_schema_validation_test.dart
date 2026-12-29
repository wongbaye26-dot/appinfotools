// CLI 报告也要通过 v16 契约的实例校验（additionalProperties:false 之后）。
//
// 用真实夹具走一遍 HeadlessAnalyzer → buildGuiAlignedReport，避免合成输入
// 漏掉「真实解析才会出现的键」。
import 'dart:convert';
import 'dart:io';

import 'package:analysis_model/schema_validation.dart';
import 'package:app_analysis/app_analysis.dart';
import 'package:test/test.dart';

void main() {
  test('真实夹具的 CLI 报告通过 v16 契约', () async {
    final schema =
        jsonDecode(
              File(
                '../../docs/contracts/analysis-report-v16.schema.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;

    final outcome = await HeadlessAnalyzer.analyze(
      '../../test/fixtures/apk/icon-png.apk',
    );
    expect(outcome, isNotNull);
    final report = buildGuiAlignedReport(outcome!.json);

    final violations = validateJsonSchema(report, schema);
    expect(violations, isEmpty, reason: violations.take(10).join('\n'));
  });

  test('带 --secrets / --vuln 的 CLI 报告也通过 v16 契约', () {
    final schema =
        jsonDecode(
              File(
                '../../docs/contracts/analysis-report-v16.schema.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    final report = buildGuiAlignedReport({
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
    });

    expect(report['secrets'], isA<List>());
    final violations = validateJsonSchema(report, schema);
    expect(violations, isEmpty, reason: violations.take(10).join('\n'));
  });
}
