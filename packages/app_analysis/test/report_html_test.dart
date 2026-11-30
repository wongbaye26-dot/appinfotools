// CLI 的 `--format html`：自包含、全部转义、只渲染已有字段。
//
// 这里既测渲染器，也测「GUI 对齐」这条入口 —— 否则 HTML 可能悄悄换回另一套
// 字段名，读者在两个入口看到不同结论。

import 'package:app_analysis/app_analysis.dart';
import 'package:test/test.dart';

Map<String, dynamic> _cliReport() => {
  'schema': 'appinfotool.cli.v1',
  'generatedAt': '2026-11-30T00:00:00.000Z',
  'platform': 'android',
  'archiveType': 'APK',
  'file': {'path': '/tmp/demo.apk', 'size': 1024, 'sha256': 'abc'},
  'package': {
    'name': 'com.demo',
    'displayName': 'Demo <script>alert(1)</script>',
    'versionName': '1.0',
  },
  'permissions': ['android.permission.CAMERA', 'android.permission.INTERNET'],
  'security': {
    'severityCounts': {'high': 1},
    'findings': [
      {
        'ruleId': 'ANDROID-X',
        'severity': 'high',
        'category': 'network',
        'finding': 'Pipe | in text\nand <b>newline</b>',
        'evidence': [
          {
            'source': 'manifest',
            'location': 'AndroidManifest.xml / manifest',
            'detail': '<script>bad()</script>',
          },
        ],
      },
    ],
    'coverage': [
      {'id': 'android.manifest', 'status': 'covered'},
    ],
  },
  'libraries': {
    'dataVersion': 50,
    'identifiedSdks': 1,
    'components': [
      {'label': 'ACRA', 'count': 4},
    ],
  },
  'secrets': [
    {
      'kind': 'githubToken',
      'confidence': 'high',
      'redactedValue': 'ghp_…abcd',
      'location': 'assets/config.json',
    },
  ],
  'vulnerabilities': [
    {
      'id': 'OSV-2024-1',
      'severity': 'high',
      'coordinate': 'lodash@4.17.20',
      'summary': 'Prototype pollution <script>x</script>',
    },
  ],
  'limitations': [
    {'code': 'android.dex.noContent', 'text': 'DEX 未读取'},
  ],
};

void main() {
  group('ReportHtml', () {
    test('渲染自包含文档，且所有包内文本都被转义', () {
      final html = ReportHtml.fromCliJson(_cliReport());

      expect(html, startsWith('<!doctype html>'));
      expect(html, contains('</html>'));
      expect(html, contains('schema v16'));
      expect(html, contains('Demo &lt;script&gt;alert(1)&lt;/script&gt;'));
      expect(html, isNot(contains('<script>alert(1)</script>')));
      expect(html, contains('&lt;b&gt;newline&lt;/b&gt;'));
      expect(html, contains('&lt;script&gt;bad()&lt;/script&gt;'));
      // 不引用外部资源：单文件才能直接发给别人。
      expect(html, isNot(contains('http://')));
      expect(html, isNot(contains('https://')));
      expect(html, isNot(contains('<link ')));
    });

    test('保留证据、覆盖与 limitations 的可读结构', () {
      final html = ReportHtml.fromCliJson(_cliReport());
      expect(html, contains('ANDROID-X'));
      expect(html, contains('AndroidManifest.xml / manifest'));
      expect(html, contains('android.manifest'));
      expect(html, contains('android.dex.noContent'));
      expect(html, contains('DEX 未读取'));
      expect(html, contains('Secrets'));
      expect(html, contains('ghp_…abcd'));
    });

    test('产物、权限、组件与漏洞按节渲染，字节数人类可读', () {
      final html = ReportHtml.fromCliJson(_cliReport());
      expect(html, contains('Artifact'));
      expect(html, contains('demo.apk'));
      expect(html, contains('1.0 KB'));
      expect(html, contains('abc'));
      expect(html, contains('Permissions (2)'));
      expect(html, contains('android.permission.INTERNET'));
      expect(html, contains('Components (1)'));
      expect(html, contains('ACRA'));
      expect(html, contains('Vulnerabilities (1)'));
      expect(html, contains('OSV-2024-1'));
      expect(html, contains('lodash@4.17.20'));
      expect(html, contains('&lt;script&gt;x&lt;/script&gt;'));
    });

    test('空报告不编造章节内容', () {
      final html = ReportHtml.render({
        'reportSchemaVersion': 16,
        'application': {'appName': 'Empty'},
        'findings': <Object>[],
        'coverage': {'entries': <Object>[]},
        'limitations': <Object>[],
      });
      expect(html, contains('No findings in this report.'));
      expect(html, contains('Coverage was not recorded.'));
      expect(html, contains('None recorded.'));
      expect(html, isNot(contains('Secrets')));
      expect(html, isNot(contains('Vulnerabilities')));
      expect(html, contains('No permissions declared.'));
    });
  });
}
