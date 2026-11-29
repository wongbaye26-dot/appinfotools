import 'dart:io';

import 'package:app_analysis/app_analysis.dart';
import 'package:test/test.dart';

Map<String, dynamic> _cli({bool withSecurity = true}) => {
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
    'minSdk': 24,
    'targetSdk': 36,
  },
  'permissions': ['android.permission.INTERNET'],
  'components': [
    {'type': 'activity', 'name': 'com.example.Main', 'exported': true},
  ],
  'security': withSecurity
      ? {
          'findingCount': 1,
          'severityCounts': {'p1': 1},
          'findings': [
            {'ruleId': 'R1', 'severity': 'p1', 'finding': 'x'},
          ],
          'coverage': [
            {'id': 'manifest', 'status': 'covered', 'covered': true},
            {'id': 'dex', 'status': 'notCovered', 'covered': false},
          ],
          'limitations': ['nativePacked'],
        }
      : null,
  'libraries': {'dataVersion': 50},
  'limitations': [
    {'code': 'aab.noSigningBlock', 'detail': 'no block'},
  ],
};

void main() {
  test('映射到 GUI schema 的关键字段', () {
    final report = buildGuiAlignedReport(_cli());

    expect(report['reportSchemaVersion'], guiReportSchemaVersion);
    expect(report['inputArtifact']['path'], '/tmp/a.apk');
    expect(report['inputArtifact']['sha256'], 'ab' * 32);
    expect(report['application']['packageName'], 'com.example');
    expect(report['application']['versionName'], '1.0');
    expect(report['findings'], hasLength(1));
    expect(report['coverage']['hasGaps'], isTrue);
    expect(report['libraries']['dataVersion'], 50);
    expect(report['producedBy'], 'appinfotool-cli');
  });

  test('CLI 没有的 GUI 分节显式列出，不伪装成空', () {
    final report = buildGuiAlignedReport(_cli());
    final unavailable = report['unavailableSections'] as List;
    expect(unavailable, contains('analysisRun'));
    expect(unavailable, contains('network'));
    expect(unavailable, isNot(contains('findings')));
  });

  test('没有安全分析时 findings/coverage/security 为 null', () {
    final report = buildGuiAlignedReport(_cli(withSecurity: false));
    expect(report['findings'], isNull);
    expect(report['coverage'], isNull);
    expect(report['security'], isNull);
  });

  test('限制项合并 CLI 与安全引擎两处', () {
    final report = buildGuiAlignedReport(_cli());
    final codes = [
      for (final item in report['limitations'] as List) (item as Map)['code'],
    ];
    expect(codes, contains('aab.noSigningBlock'));
    expect(codes, contains('nativePacked'));
  });

  test('GUI 报告 schema 版本与映射常量一致', () {
    final file = File('../../lib/utils/analysis_report.dart');
    if (!file.existsSync()) {
      // 从仓库根目录跑包测试时路径不同；跳过而不是误报失败。
      return;
    }
    final match = RegExp(
      r'reportSchemaVersion\s*=\s*(\d+)',
    ).firstMatch(file.readAsStringSync());
    expect(match, isNotNull);
    expect(int.parse(match!.group(1)!), guiReportSchemaVersion);
  });
}
