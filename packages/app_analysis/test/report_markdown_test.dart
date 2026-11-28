import 'package:app_analysis/app_analysis.dart';
import 'package:test/test.dart';

Map<String, dynamic> _report() => {
  'schema': 'appinfotool.cli.v1',
  'generatedAt': '2026-11-28T00:00:00.000Z',
  'platform': 'android',
  'archiveType': 'APK',
  'file': {'path': '/tmp/demo.apk', 'size': 1024, 'sha256': 'abc'},
  'package': {'name': 'com.demo', 'displayName': 'Demo', 'versionName': '1.0'},
  'signature': {
    'schemes': ['v2'],
    'certificates': [
      {
        'scheme': 'v2',
        'subject': 'CN=Demo',
        'notAfter': '2030-01-01T00:00:00.000Z',
        'sha256': 'ff',
      },
    ],
  },
  'permissions': ['android.permission.CAMERA'],
  'security': {
    'severityCounts': {'high': 1},
    'findings': [
      {
        'ruleId': 'ANDROID-X',
        'severity': 'high',
        'category': 'network',
        'finding': 'Pipe | in text\nand newline',
      },
    ],
    'coverage': [
      {
        'id': 'android.manifest',
        'status': 'covered',
        'covered': null,
        'limit': null,
      },
    ],
  },
  'libraries': {
    'dataVersion': 50,
    'identifiedSdks': 1,
    'components': [
      {'label': 'ACRA', 'count': 4, 'ruleId': 1549},
    ],
  },
  'limitations': [
    {'code': 'aab.noSigningBlock'},
  ],
};

void main() {
  test('Markdown 报告包含关键小节与数字', () {
    final markdown = ReportMarkdown.render(_report());
    expect(markdown, contains('# AppInfoTool report — Demo 1.0'));
    expect(markdown, contains('## Signature'));
    expect(markdown, contains('v2'));
    expect(markdown, contains('## Permissions (1)'));
    expect(markdown, contains('## Findings (1)'));
    expect(markdown, contains('## Coverage'));
    expect(markdown, contains('## Libraries (1 identified)'));
    expect(markdown, contains('## Limitations'));
    expect(markdown, contains('aab.noSigningBlock'));
  });

  test('表格单元格里的竖线会转义，换行折叠成空格', () {
    final markdown = ReportMarkdown.render(_report());
    expect(markdown, contains(r'Pipe \| in text and newline'));
    expect(markdown.contains('Pipe | in text\nand newline'), isFalse);
  });

  test('空发现与空权限给出明确文案而不是空表', () {
    final report = _report()
      ..['permissions'] = const []
      ..['security'] = {'findings': const [], 'coverage': const []};
    final markdown = ReportMarkdown.render(report);
    expect(markdown, contains('## Permissions (0)'));
    expect(markdown, contains('- None declared.'));
    expect(markdown, contains('- No findings.'));
  });
}
