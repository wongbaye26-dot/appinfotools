import 'package:analysis_model/analysis_model.dart';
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
    expect(report['inputArtifact']['fileName'], 'a.apk');
    expect(report['inputArtifact']['sizeBytes'], 10);
    expect(report['inputArtifact']['path'], '/tmp/a.apk');
    expect(report['inputArtifact']['sha256'], 'ab' * 32);
    // 键名与 GUI 对齐：appName/packageId/version/buildNumber。
    expect(report['application']['appName'], 'Example');
    expect(report['application']['packageId'], 'com.example');
    expect(report['application']['version'], '1.0');
    expect(report['application']['buildNumber'], '1');
    expect(report['findings'], hasLength(1));
    expect(report['coverage']['hasGaps'], isTrue);
    expect(report['libraries']['dataVersion'], 50);
    expect(report['producedBy'], 'appinfotool-cli');
  });

  test('CLI 没有的 GUI 分节显式列出，不伪装成空', () {
    final report = buildGuiAlignedReport(_cli());
    final unavailable = (report['unavailableSections'] as List).cast<String>();
    expect(unavailable, contains('analysisRun'));
    expect(unavailable, contains('network'));
    expect(unavailable, isNot(contains('findings')));
    // 两边的顶层键集合必须互相自洽：产出的键在契约键里，缺的键不重不漏。
    final produced = report.keys.where((k) => k != 'unavailableSections');
    final Set<String> remain;
    expect({
      ...ReportSchema.topLevelKeys,
      ...ReportSchema.cliExtraKeys,
    }, containsAll(produced));
    expect(
      unavailable.toSet().intersection(produced.toSet()),
      isEmpty,
      reason: '同一个键不能既产出又声明缺失',
    );
    remain = ReportSchema.topLevelKeys
        .difference(ReportSchema.cliExtraKeys)
        .difference(produced.toSet())
        .difference(unavailable.toSet());
    // 剩下的键既没产出也没声明缺失 —— 允许（CLI 里没有对应概念），但一旦
    // 数量变化就说明契约加了键而 CLI 忘了表态，测试会提醒。
    expect(remain, {
      'reportId',
      'securitySummary',
      'secrets',
      'dispositions',
      'sbom',
    });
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

  test('CLI 报告满足契约的 required 键', () {
    final report = buildGuiAlignedReport(_cli());
    const required = [
      'reportSchemaVersion',
      'findings',
      'security',
      'inputArtifact',
      'application',
      'coverage',
    ];
    for (final key in required) {
      expect(report.containsKey(key), isTrue, reason: '缺 required 键 $key');
    }
    for (final key in required.where((k) => k != 'security')) {
      expect(report[key], isNotNull, reason: 'required 键 $key 为 null');
    }
  });
}
