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
        'recommendation': 'Review the upload path | manually.',
        'limitation': 'Static clues only.',
      },
      {
        'ruleId': 'ANDROID-Y',
        'severity': 'low',
        'category': 'config',
        'finding': 'No extras.',
      },
    ],
    'coverage': [
      {
        'id': 'android.manifest',
        'status': 'covered',
        'covered': null,
        'limit': null,
      },
      {
        'id': 'android.dex.strings',
        'status': 'partial',
        'covered': 2,
        'limit': 4,
        'note': 'budget hit',
      },
    ],
  },
  'libraries': {
    'dataVersion': 50,
    'identifiedSdks': 1,
    'components': [
      {
        'label': 'ACRA',
        'count': 2,
        'ruleId': 1549,
        'hits': [
          {'name': 'org.acra.ACRA', 'source': 'exact'},
          {'name': 'org.acra.annotation', 'source': 'exact'},
        ],
      },
    ],
  },
  'limitations': [
    {'code': 'aab.noSigningBlock'},
  ],
  'vulnerabilities': {
    'database': {'source': 'osv', 'entries': 10, 'enrichmentEntries': 0},
    'componentCount': 3,
    'hits': [
      {
        'id': 'OSV-2024-1',
        'severity': 'high',
        'cvssScore': 7.5,
        'cvssVector': 'CVSS:3.1/AV:N',
        'coordinate': 'lodash@4.17.20',
        'summary': 'Prototype pollution',
      },
    ],
  },
  'secrets': {
    'scanner': 'regex',
    'scannedEntries': 5,
    'scannedBytes': 1024,
    'skippedByBudget': 0,
    'matchCount': 1,
    'matches': [
      {
        'id': 'm1',
        'ruleId': 'githubToken',
        'kind': 'githubToken',
        'confidence': 'high',
        'redactedValue': 'ghp_…abcd',
        'location': 'assets/config.json',
      },
    ],
  },
};

void main() {
  test('Markdown 报告包含关键小节与数字', () {
    final markdown = ReportMarkdown.render(_report());
    expect(markdown, contains('# AppInfoTool report — Demo 1.0'));
    expect(markdown, contains('## Signature'));
    expect(markdown, contains('v2'));
    expect(markdown, contains('## Permissions (1)'));
    expect(markdown, contains('## Findings (2)'));
    expect(markdown, contains('## Coverage'));
    expect(markdown, contains('## Libraries (1 identified)'));
    expect(markdown, contains('| ACRA | 2 | `1549` |'));
    expect(markdown, contains('## Limitations'));
    expect(markdown, contains('aab.noSigningBlock'));
  });

  test('表格单元格里的竖线会转义，换行折叠成空格', () {
    final markdown = ReportMarkdown.render(_report());
    expect(markdown, contains(r'Pipe \| in text and newline'));
    expect(markdown.contains('Pipe | in text\nand newline'), isFalse);
  });

  test('建议与局限单列小节，覆盖表带说明列', () {
    final markdown = ReportMarkdown.render(_report());
    expect(markdown, contains('### Recommendations and limitations'));
    expect(markdown, contains('- **`ANDROID-X`**'));
    expect(
      markdown,
      contains(r'  - Recommendation: Review the upload path \| manually.'),
    );
    expect(markdown, contains('  - Limitation: Static clues only.'));
    // 没有建议 / 局限的发现不列空条目。
    expect(markdown, isNot(contains('- **`ANDROID-Y`**')));
    expect(
      markdown,
      contains('| Dimension | Status | Covered / limit | Note |'),
    );
    expect(
      markdown,
      contains('| `android.dex.strings` | `partial` | 2 / 4 | budget hit |'),
    );
    expect(markdown, contains('| `android.manifest` | `covered` | - |  |'));
  });

  test('漏洞与敏感信息按真实 CLI 形状（hits / matches）渲染', () {
    final markdown = ReportMarkdown.render(_report());
    expect(markdown, contains('## Vulnerabilities (1)'));
    expect(
      markdown,
      contains('| Severity | ID | CVSS | Component | Summary |'),
    );
    expect(
      markdown,
      contains(
        '| high | `OSV-2024-1` | 7.5 · CVSS:3.1/AV:N | `lodash@4.17.20` | Prototype pollution |',
      ),
    );
    expect(markdown, contains('## Secrets (1)'));
    expect(
      markdown,
      contains('| Kind | Confidence | Redacted value | Location |'),
    );
    expect(
      markdown,
      contains('| githubToken | high | `ghp_…abcd` | `assets/config.json` |'),
    );
  });

  test('没有漏洞 / 敏感信息 / 建议时不出现对应小节', () {
    final report = _report()
      ..remove('vulnerabilities')
      ..remove('secrets')
      ..['security'] = {
        'findings': [
          {'ruleId': 'ANDROID-Z', 'severity': 'info', 'finding': 'plain'},
        ],
        'coverage': <Object>[],
      };
    final markdown = ReportMarkdown.render(report);
    expect(markdown, isNot(contains('## Vulnerabilities')));
    expect(markdown, isNot(contains('## Secrets')));
    expect(markdown, isNot(contains('Recommendations and limitations')));
  });

  test('security 为 null（如 AAB）时写「未执行安全审计」，不写「没有发现」', () {
    final markdown = ReportMarkdown.render(_report()..['security'] = null);
    expect(
      markdown,
      contains('- Security audit was not performed for this package.'),
    );
    expect(markdown, isNot(contains('- No findings.')));
  });

  test('空发现与空权限给出明确文案而不是空表', () {
    final report = _report()
      ..['permissions'] = const []
      ..remove('vulnerabilities')
      ..remove('secrets')
      ..['security'] = {'findings': const [], 'coverage': const []};
    final markdown = ReportMarkdown.render(report);
    expect(markdown, contains('## Permissions (0)'));
    expect(markdown, contains('- None declared.'));
    expect(markdown, contains('- No findings.'));
    expect(markdown, isNot(contains('## Vulnerabilities')));
    expect(markdown, isNot(contains('## Secrets')));
  });
}
