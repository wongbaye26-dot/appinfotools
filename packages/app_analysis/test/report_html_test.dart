// CLI 的 `--format html`：自包含、全部转义、只渲染已有字段，
// 并且与 GUI 导出的 HTML 报告同一套章节与口径（英文固定文案）。
//
// 这里既测渲染器，也测「GUI 对齐」这条入口 —— 否则 HTML 可能悄悄换回另一套
// 字段名或另一套统计口径，读者在两个入口看到不同结论。

import 'dart:convert';

import 'package:app_analysis/app_analysis.dart';
import 'package:test/test.dart';

/// HTML 转义会把 `/` 也写成 `&#47;`（与 GUI 的 `HtmlEscape` 一致）。
String _esc(String s) => const HtmlEscape().convert(s);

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
    'severityCounts': {'p1': 1, 'p2': 1, 'p3': 1, 'info': 1, 'unknown': 1},
    'findings': [
      {
        'ruleId': 'ANDROID-X',
        'severity': 'p1',
        'confidence': 'suspected',
        'category': 'network',
        'finding': 'Pipe | in text\nand <b>newline</b>',
        'recommendation': 'Do not ship <b>debug</b>',
        'limitation': 'Static only.',
        'evidence': [
          {
            'source': 'manifest',
            'location': 'AndroidManifest.xml / manifest',
            'detail': '<script>bad()</script>',
          },
          {
            'source': 'dexString',
            'location': 'classes.dex',
            'detail': 'api.example.com',
          },
        ],
      },
      {
        'ruleId': 'ANDROID-Y',
        'severity': 'p2',
        'confidence': 'confirmed',
        'finding': 'Y',
      },
      {
        'ruleId': 'ANDROID-Z',
        'severity': 'p3',
        'confidence': 'independentCapability',
        'finding': 'Z',
      },
      {
        'ruleId': 'ANDROID-I',
        'severity': 'info',
        'confidence': 'unknown',
        'finding': 'I',
      },
      {'ruleId': 'ANDROID-U', 'severity': 'unknown', 'finding': 'U'},
    ],
    'coverage': [
      {'id': 'android.manifest', 'status': 'covered', 'covered': 1, 'limit': 1},
      {
        'id': 'android.dex.strings',
        'status': 'partial',
        'covered': 2,
        'limit': 4,
        'note': 'budget hit',
      },
      {'id': 'android.signature', 'status': 'notApplicable'},
    ],
    'limitations': ['nativePacked'],
  },
  'libraries': {
    'dataVersion': 50,
    'identifiedSdks': 1,
    'components': [
      {
        'label': 'ACRA',
        'iconId': null,
        'ruleId': 1549,
        'count': 2,
        'hits': [
          {
            'name': 'org.acra.ACRA',
            'source': 'exact',
            'abis': <String>[],
            'sizeBytes': 0,
          },
          {
            'name': 'org.acra.annotation',
            'source': 'exact',
            'abis': <String>[],
            'sizeBytes': 0,
          },
        ],
      },
    ],
  },
  // 真实 CLI 形状：secrets 是扫描摘要对象（命中在 matches 里），
  // vulnerabilities 是 {database, componentCount, hits}。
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
        'valueSha256': 'ff',
        'location': 'assets/config.json',
        'context': 'token=***',
        'extractorId': 'regex',
      },
    ],
  },
  'vulnerabilities': {
    'database': {'source': 'osv', 'entries': 10, 'enrichmentEntries': 0},
    'componentCount': 3,
    'hits': [
      {
        'id': 'OSV-2024-1',
        'severity': 'high',
        'coordinate': 'lodash@4.17.20',
        'summary': 'Prototype pollution <script>x</script>',
      },
    ],
  },
  'limitations': [
    {'code': 'android.dex.noContent', 'text': 'DEX 未读取'},
  ],
};

/// GUI 报告形状（带渲染期字段）的完整样本：CLI 渲染器对这些字段同样支持。
Map<String, dynamic> _guiShapedReport() => {
  'reportSchemaVersion': 16,
  'generatedAt': '2026-11-29T12:00:00.000Z',
  'inputArtifact': {'fileName': 'x.ipa', 'sizeBytes': 2048, 'sha256': 'def'},
  'application': {
    'platform': 'ios',
    'appName': 'Gui Demo',
    'packageId': 'com.gui.demo',
    'version': '2.0',
  },
  'securitySummary': {
    'counts': {'p1': 1, 'p2': 1},
    'coverageGapCount': 1,
    'includesRuntimeEvidence': false,
  },
  'hardeningBannerLocalized': {
    'title': 'Hardened package',
    'body': 'Rules are mostly silent on this package.',
  },
  'capabilitySummary': [
    {
      'label': 'Data exfiltration',
      'count': 2,
      'rules': ['IOS-RULE-C', 'IOS-CAMERA'],
    },
  ],
  'capabilityAggregate': [
    {
      'label': 'Camera',
      'severity': 'P1',
      'count': 1,
      'rules': ['IOS-CAMERA'],
    },
  ],
  'findings': [
    {
      'ruleId': 'IOS-RULE-C',
      'severity': 'p1',
      'confidence': 'suspected',
      'finding': 'RAW-FINDING',
      'findingLocalized': 'Localized finding',
      'recommendationLocalized': 'Localized recommendation',
      'evidence': [
        {
          'source': 'infoPlist',
          'sourceLocalized': 'Info.plist',
          'location': 'Info.plist',
          'detail': 'NSPhotoLibraryUsageDescription',
        },
      ],
    },
    {
      'ruleId': 'IOS-CAMERA',
      'severity': 'p2',
      'confidence': 'confirmed',
      'finding': 'Camera',
      'evidence': <Object>[],
    },
  ],
  'coverage': {
    'entries': [
      {
        'id': 'ios.infoPlist',
        'status': 'covered',
        'covered': 1,
        'limit': 1,
        'dimensionLocalized': 'Info.plist',
        'statusLocalized': 'Covered',
        'ratioText': '1/1',
      },
      {
        'id': 'ios.assets',
        'status': 'partial',
        'covered': 1,
        'limit': 2,
        'dimensionLocalized': 'Assets.car catalog',
        'statusLocalized': 'Partially covered',
        'noteLocalized': 'Only the icon rendition was decoded.',
      },
    ],
    'limitationsLocalized': ['Only static evidence was examined.'],
  },
  'network': {
    'clues': [
      {
        'type': 'domain',
        'typeLocalized': 'Domain',
        'value': 'example.com',
        'sourcePath': 'Info.plist',
      },
    ],
    'derivedClues': [
      {
        'type': 'domain',
        'typeLocalized': 'Domain',
        'value': 'hidden.example.com',
        'encoding': 'base64',
        'encodingLocalized': 'Base64',
        'sourcePath': 'classes.dex',
      },
    ],
  },
  'security': {
    'artifacts': {'totalEntries': 120, 'inventoriedEntries': 9},
    'loadGraph': {
      'nodes': [
        {'id': 'a'},
        {'id': 'b'},
      ],
      'edges': [
        {'from': 'a', 'to': 'b'},
      ],
    },
  },
  'limitations': [
    {'code': 'ios.offline_static_analysis', 'text': 'RAW-OFFLINE'},
  ],
};

void main() {
  group('ReportHtml（CLI）', () {
    test('渲染自包含文档，且所有包内文本都被转义', () {
      final html = ReportHtml.fromCliJson(_cliReport());

      expect(html, startsWith('<!doctype html>'));
      expect(html, contains('</html>'));
      expect(html, contains('<html lang="en">'));
      expect(html, contains('SCHEMA 16'));
      expect(html, contains('Demo &lt;script&gt;alert(1)&lt;&#47;script&gt;'));
      expect(html, isNot(contains('<script>alert(1)</script>')));
      expect(html, contains('&lt;b&gt;newline&lt;&#47;b&gt;'));
      expect(html, contains('&lt;script&gt;bad()&lt;&#47;script&gt;'));
      expect(html, contains('Do not ship &lt;b&gt;debug&lt;&#47;b&gt;'));
      // 不引用外部资源、不带脚本：单文件才能直接发给别人。
      expect(html, isNot(contains('http://')));
      expect(html, isNot(contains('https://')));
      expect(html, isNot(contains('<link ')));
      expect(html, isNot(contains('<script')));
    });

    test('头部与 GUI 同版式：平台 / 文件 / 大小 / SHA-256 / 生成时间 / schema', () {
      final html = ReportHtml.fromCliJson(_cliReport());
      expect(html, contains('AppInfoTool · Static Inspection Report'));
      expect(html, contains('com.demo · 1.0 · Android<br>'));
      expect(html, contains('FILE demo.apk · 1.0 KB<br>'));
      expect(html, contains('SHA-256 abc<br>'));
      expect(
        html,
        contains(
          'GENERATED 2026-11-30T00:00:00.000Z · SCHEMA 16</div></header>',
        ),
      );
      // 头部不再是「包名 · v版本 · schema」那套自造格式。
      expect(html, isNot(contains('schema v16')));
    });

    test('统计卡片与 GUI 同口径：p0+p1 高危、p2+p3 待复核、其余信息、覆盖缺口', () {
      final html = ReportHtml.fromCliJson(_cliReport());
      expect(
        html,
        contains('<div class="num">1</div><div class="label">HIGH</div>'),
      );
      expect(
        html,
        contains('<div class="num">2</div><div class="label">REVIEW</div>'),
      );
      expect(
        html,
        contains('<div class="num">2</div><div class="label">INFO</div>'),
      );
      expect(
        html,
        contains(
          '<div class="num">1</div><div class="label">COVERAGE GAPS</div>',
        ),
        reason: '只有 partial 那条算缺口；covered / notApplicable 不算',
      );
      expect(
        html,
        contains(
          'Static evidence only. The sample was not executed and no network '
          'access was performed.',
        ),
      );
    });

    test('旧分组键（high / review / info）仍按原口径回退', () {
      final html = ReportHtml.render({
        'reportSchemaVersion': 16,
        'application': {'appName': 'Legacy'},
        'security': {
          'severityCounts': {'high': 2, 'review': 1, 'info': 3},
        },
        'findings': <Object>[],
      });
      expect(
        html,
        contains('<div class="num">2</div><div class="label">HIGH</div>'),
      );
      expect(
        html,
        contains('<div class="num">1</div><div class="label">REVIEW</div>'),
      );
      expect(
        html,
        contains('<div class="num">3</div><div class="label">INFO</div>'),
      );
      expect(
        html,
        contains(
          '<div class="num">0</div><div class="label">COVERAGE GAPS</div>',
        ),
      );
    });

    test('发现项与 GUI 同列：严重度徽标 / 置信度文案 / 建议 / 局限 / 证据', () {
      final html = ReportHtml.fromCliJson(_cliReport());
      expect(
        html,
        contains(
          '<th>Severity</th><th>Rule</th><th>Finding</th><th>Evidence</th>',
        ),
      );
      expect(html, contains('<td class="high">P1</td>'));
      expect(html, contains('<td class="review">P2</td>'));
      expect(html, contains('<td class="review">P3</td>'));
      expect(html, contains('<td class="info">INFO</td>'));
      expect(html, contains('<td class="info">?</td>'));
      expect(
        html,
        contains(
          '<td><code>ANDROID-X</code><br><span class="tag">Suspected</span></td>',
        ),
      );
      expect(html, contains('<span class="tag">Confirmed</span>'));
      expect(html, contains('<span class="tag">Capability only</span>'));
      expect(html, contains('<span class="tag">Unknown</span>'));
      expect(html, isNot(contains('<span class="tag">suspected</span>')));
      expect(
        html,
        isNot(contains('<span class="tag">independentCapability</span>')),
      );
      expect(html, contains('Recommendation: Do not ship'));
      expect(html, contains('Limitation: Static only.'));
      // 证据来源按英文标签呈现，不印枚举名。
      expect(
        html,
        contains(
          '<code>AndroidManifest.xml</code> '
          '<code>${_esc('AndroidManifest.xml / manifest')}</code>',
        ),
      );
      expect(
        html,
        contains('<code>DEX strings</code> <code>classes.dex</code>'),
      );
      expect(html, isNot(contains('<code>dexString</code>')));
      expect(html, contains('No itemized evidence'));
    });

    test('证据最多列 6 条并合并「N more」，验证路径在存在时渲染', () {
      final html = ReportHtml.render({
        'reportSchemaVersion': 16,
        'application': {'appName': 'Many'},
        'findings': [
          {
            'ruleId': 'R-MANY',
            'severity': 'p0',
            'confidence': 'confirmed',
            'finding': 'F',
            'recommendation': 'REC',
            'verificationLocalized': 'Verify <it>',
            'evidence': [
              for (var i = 0; i < 8; i++)
                {'source': 'manifest', 'location': 'loc$i', 'detail': 'd$i'},
            ],
          },
        ],
      });
      expect(html, contains('<td class="high">P0</td>'));
      expect(html, contains('Recommendation: REC'));
      expect(html, contains('How to verify: Verify &lt;it&gt;'));
      expect(html, contains('loc0'));
      expect(html, contains('loc5'));
      expect(html, isNot(contains('loc6')));
      expect(html, contains('<div class="note">2 more</div>'));
    });

    test('覆盖表与 GUI 同列：状态文案 / 覆盖量 / 说明，无法量化显示 —', () {
      final html = ReportHtml.fromCliJson(_cliReport());
      expect(
        html,
        contains(
          '<th>Dimension</th><th>Status</th>'
          '<th>${_esc('Covered / limit')}</th><th>Note</th>',
        ),
      );
      expect(html, contains('<tr><td>android.manifest</td><td>Covered</td>'));
      expect(html, contains('<td>${_esc('1 / 1')}</td>'));
      expect(
        html,
        contains('<tr><td>android.dex.strings</td><td>Partially covered</td>'),
      );
      expect(html, contains('<td>${_esc('2 / 4')}</td><td>budget hit</td>'));
      expect(
        html,
        contains('<tr><td>android.signature</td><td>Not applicable</td>'),
      );
      expect(html, contains('<td>—</td><td></td>'));
      expect(html, isNot(contains('0 / —')));
      expect(html, isNot(contains('<td>covered</td>')));
      expect(html, isNot(contains('<td>partial</td>')));
    });

    test('覆盖量优先用 ratioText，与 GUI / Markdown 同口径', () {
      final html = ReportHtml.render({
        'reportSchemaVersion': 16,
        'application': {'appName': 'Ratio'},
        'coverage': {
          'entries': [
            {
              'id': 'ios.infoPlist',
              'status': 'covered',
              'covered': 3,
              'limit': 3,
              'ratioText': '3/3',
            },
          ],
        },
      });
      expect(html, contains('<td>${_esc('3/3')}</td>'));
      expect(html, isNot(contains(_esc('3 / 3'))));
    });

    test('局限：GUI 渲染副本的本地化句子优先，CLI 用 code + 英文说明', () {
      final cli = ReportHtml.fromCliJson(_cliReport());
      expect(cli, contains('<h2>Coverage Limitations</h2>'));
      expect(
        cli,
        contains('<li><code>android.dex.noContent</code> — DEX 未读取</li>'),
      );
      expect(cli, contains('<li><code>nativePacked</code></li>'));

      final gui = ReportHtml.render(_guiShapedReport());
      expect(gui, contains('<li>Only static evidence was examined.</li>'));
      expect(gui, isNot(contains('RAW-OFFLINE')));
    });

    test('GUI 形状的完整报告：能力视图 / 加固横幅 / 网络线索 / 结构证据都按同一标记渲染', () {
      final html = ReportHtml.render(_guiShapedReport());
      expect(html, contains('<h2>Capability overview</h2>'));
      expect(html, contains('<h2>Capability aggregation</h2>'));
      expect(html, contains('IOS-RULE-C'));
      expect(html, contains('IOS-CAMERA'));
      expect(html, contains('<td>P1</td>'));
      expect(
        html,
        contains('<div class="callout"><strong>Hardened package</strong>'),
      );
      expect(html, contains('Rules are mostly silent on this package.'));
      expect(html, contains('<h2>Static network clues</h2>'));
      expect(html, contains('<span class="tag">Domain</span>'));
      expect(html, contains('<h3>Decoded candidates (1)</h3>'));
      expect(html, contains('<td>Base64</td>'));
      expect(html, contains('<h2>Structural evidence</h2>'));
      expect(
        html,
        contains(
          '<div class="num">120</div><div class="label">ZIP ENTRIES</div>',
        ),
      );
      expect(
        html,
        contains(
          '<div class="num">9</div><div class="label">SECURITY ARTIFACTS</div>',
        ),
      );
      expect(
        html,
        contains('<div class="num">2</div><div class="label">LOAD NODES</div>'),
      );
      expect(
        html,
        contains('<div class="num">1</div><div class="label">LOAD EDGES</div>'),
      );
      // 渲染期本地化文本优先于英文回退。
      expect(html, contains('Localized finding'));
      expect(html, isNot(contains('RAW-FINDING')));
      expect(html, contains('Localized recommendation'));
      // GUI 形状没有 CLI 独有的分节。
      expect(html, isNot(contains('<h2>Artifact</h2>')));
      expect(html, isNot(contains('Permissions (')));
      expect(html, isNot(contains('Components (')));
      expect(html, isNot(contains('Secrets')));
    });

    test('CLI 独有分节：Artifact 附加字段 / 权限 / 组件 / 漏洞 / 敏感信息', () {
      final html = ReportHtml.fromCliJson(_cliReport());
      expect(html, contains('<h2>Artifact</h2>'));
      expect(html, contains(_esc('/tmp/demo.apk')));
      expect(html, contains('Archive type'));
      expect(html, contains('APK'));
      expect(html, contains('Permissions (2)'));
      expect(html, contains('android.permission.INTERNET'));
      expect(html, contains('Components (1)'));
      expect(html, contains('<td>ACRA</td><td>2</td>'));
      expect(html, contains('<td class="mono">1549</td>'));
      expect(html, contains('Vulnerabilities (1)'));
      expect(html, contains('OSV-2024-1'));
      expect(html, contains('lodash@4.17.20'));
      expect(html, contains('Prototype pollution'));
      expect(html, contains('Secrets'));
      expect(html, contains('ghp_…abcd'));
      expect(html, contains(_esc('assets/config.json')));
    });

    test('空报告不编造章节内容', () {
      final html = ReportHtml.render({
        'reportSchemaVersion': 16,
        'application': {'appName': 'Empty'},
        'findings': <Object>[],
        'coverage': {'entries': <Object>[]},
        'limitations': <Object>[],
        'permissions': <Object>[],
      });
      expect(html, contains('No structured findings in this analysis.'));
      expect(html, contains('No coverage records.'));
      expect(html, isNot(contains('Coverage Limitations')));
      expect(html, isNot(contains('Secrets')));
      expect(html, isNot(contains('Vulnerabilities')));
      expect(html, contains('No permissions declared.'));
      // CLI 没产出的分节整节不出现，不写「没发现网络线索」这种假结论。
      expect(html, isNot(contains('Static network clues')));
      expect(html, isNot(contains('No network clues extracted')));
      expect(html, isNot(contains('Structural evidence')));
      expect(html, isNot(contains('Capability overview')));
      expect(html, isNot(contains('Capability aggregation')));
      expect(html, isNot(contains('<h2>Artifact</h2>')));
      expect(html, isNot(contains('class="callout"')));
      // 目录只列实际存在的小节（Findings / Coverage / Permissions）。
      expect(html, contains('href="#findings"'));
      expect(html, contains('href="#coverage"'));
      expect(html, contains('href="#permissions"'));
      expect(html, isNot(contains('href="#limitations"')));
    });

    test('security 为 null（如 AAB）的报告：局限里写明未执行安全审计', () {
      final html = ReportHtml.fromCliJson({
        'schema': 'appinfotool.cli.v1',
        'generatedAt': '2026-12-30T00:00:00.000Z',
        'platform': 'android',
        'archiveType': 'AAB',
        'file': {'path': '/tmp/demo.aab', 'size': 1024, 'sha256': 'abc'},
        'package': {
          'name': 'com.demo',
          'displayName': 'Demo',
          'versionName': '1.0',
        },
        'permissions': <String>[],
        'security': null,
        'libraries': null,
        'limitations': [
          {'code': 'aab.noSigningBlock', 'detail': 'no block'},
        ],
      });
      expect(html, contains('Coverage Limitations'));
      expect(html, contains('report.security_not_analyzed'));
      expect(
        html,
        contains('Security audit was not performed for this package.'),
      );
      expect(html, contains('No structured findings in this analysis.'));
      expect(html, contains('No coverage records.'));
    });

    test('CLI 对齐报告通过 v16 形状：不出现 GUI 没有的顶层键', () {
      final aligned = buildGuiAlignedReport(_cliReport());
      expect(aligned['reportSchemaVersion'], 16);
      expect(aligned['findings'], isA<List>());
      final finding = (aligned['findings'] as List).first as Map;
      expect(finding['recommendation'], 'Do not ship <b>debug</b>');
      expect(finding['limitation'], 'Static only.');
      final coverage = aligned['coverage'] as Map;
      final entries = coverage['entries'] as List;
      expect((entries[1] as Map)['note'], 'budget hit');
      // secrets 规整成 v16 契约的命中条目数组（GUI 形状用 fingerprint）。
      final secrets = aligned['secrets'] as List;
      expect(secrets, hasLength(1));
      final secret = secrets.single as Map;
      expect(secret['fingerprint'], 'm1');
      expect(secret['kind'], 'githubToken');
      expect(secret['location'], 'assets/config.json');
      expect(secret.containsKey('id'), isFalse);
      // 漏洞结果保持 {database, componentCount, hits} 形状。
      final vulns = aligned['vulnerabilities'] as Map;
      expect(vulns['hits'], hasLength(1));
      expect((vulns['hits'] as List).single, isA<Map>());
    });

    test('目录锚点：只列实际渲染的小节，链接与 details id 对应', () {
      final html = ReportHtml.fromCliJson(_cliReport());
      expect(html, contains('<nav class="toc">'));
      final navStart = html.indexOf('<nav class="toc">');
      final navEnd = html.indexOf('</nav>', navStart);
      final nav = html.substring(navStart, navEnd);
      const expected = [
        '#findings',
        '#coverage',
        '#limitations',
        '#artifact',
        '#permissions',
        '#components',
        '#vulnerabilities',
        '#secrets',
      ];
      var last = -1;
      for (final anchor in expected) {
        final at = nav.indexOf('href="$anchor"');
        expect(at, greaterThan(last), reason: '$anchor 应按小节顺序出现在目录里');
        last = at;
        expect(html, contains('id="${anchor.substring(1)}"'));
      }
      expect(nav, contains('>Findings</a>'));
      expect(nav, contains('>Permissions</a>'));
      expect(nav, contains('>Components</a>'));
      expect(nav, contains('>Vulnerabilities</a>'));
      expect(nav, contains('>Secrets</a>'));
      // 目录在头部之后、第一节之前。
      expect(navStart, greaterThan(html.indexOf('</header>')));
      expect(navStart, lessThan(html.indexOf('<details class="section"')));
    });

    test('小节可折叠：details/summary 包住标题，默认展开', () {
      final html = ReportHtml.fromCliJson(_cliReport());
      expect(
        html,
        contains(
          '<details class="section" id="findings" open>'
          '<summary><h2>Findings</h2></summary>',
        ),
      );
      expect(
        html,
        contains(
          '<details class="section" id="coverage" open>'
          '<summary><h2>Coverage</h2></summary>',
        ),
      );
      expect(html, contains('</details>'));
      // CLI 没有数据的小节不渲染，也不进目录。
      expect(html, isNot(contains('<details class="section" id="network"')));
      expect(html, isNot(contains('<details class="section" id="structure"')));
    });

    test('严重度筛选：原生单选按钮 + 计数标签，不依赖脚本', () {
      final html = ReportHtml.fromCliJson(_cliReport());
      expect(html, contains('<div class="filter-scope">'));
      expect(
        html,
        contains(
          '<input type="radio" name="sev-filter" id="sev-filter-all" checked>',
        ),
      );
      expect(
        html,
        contains('<input type="radio" name="sev-filter" id="sev-filter-high">'),
      );
      expect(
        html,
        contains(
          '<input type="radio" name="sev-filter" id="sev-filter-review">',
        ),
      );
      expect(
        html,
        contains('<input type="radio" name="sev-filter" id="sev-filter-info">'),
      );
      expect(html, contains('<label for="sev-filter-all">All (5)</label>'));
      expect(html, contains('<label for="sev-filter-high">HIGH (1)</label>'));
      expect(
        html,
        contains('<label for="sev-filter-review">REVIEW (2)</label>'),
      );
      expect(html, contains('<label for="sev-filter-info">INFO (2)</label>'));
      expect(html, contains('<table class="findings">'));
      expect(html, contains('<tr data-sev="high"><td class="high">P1</td>'));
      expect(
        html,
        contains('<tr data-sev="review"><td class="review">P2</td>'),
      );
      expect(html, contains('<tr data-sev="info"><td class="info">INFO</td>'));
      expect(
        html,
        contains(
          '#sev-filter-high:checked~.findings tbody tr:not([data-sev="high"])',
        ),
      );
      expect(html, contains('{display:none}'));
      expect(html, isNot(contains('<script')));
      expect(html, contains('@media print{.toc,.filters{display:none}}'));
    });

    test('只有一种严重度时筛选条只列存在的分组', () {
      final html = ReportHtml.render({
        'reportSchemaVersion': 16,
        'application': {'appName': 'Single'},
        'findings': [
          {'ruleId': 'R-INFO', 'severity': 'info', 'finding': 'x'},
        ],
      });
      expect(html, contains('<label for="sev-filter-all">All (1)</label>'));
      expect(html, contains('<label for="sev-filter-info">INFO (1)</label>'));
      expect(html, isNot(contains('id="sev-filter-high"')));
      expect(html, isNot(contains('id="sev-filter-review"')));
    });

    test('GUI 形状报告：目录包含能力视图 / 网络 / 结构小节', () {
      final html = ReportHtml.render(_guiShapedReport());
      final nav = html.substring(
        html.indexOf('<nav class="toc">'),
        html.indexOf('</nav>'),
      );
      const expected = [
        '#capability-overview',
        '#capability-aggregate',
        '#findings',
        '#coverage',
        '#limitations',
        '#network',
        '#structure',
      ];
      var last = -1;
      for (final anchor in expected) {
        final at = nav.indexOf('href="$anchor"');
        expect(at, greaterThan(last), reason: anchor);
        last = at;
      }
      expect(nav, isNot(contains('#artifact')));
      expect(nav, isNot(contains('#secrets')));
    });
  });
}
