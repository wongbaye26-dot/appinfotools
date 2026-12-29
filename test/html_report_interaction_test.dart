// HTML 报告的交互增强：目录锚点、`<details>` 折叠小节、严重度筛选。
//
// 全部是原生 HTML / CSS（无脚本、无外链）：离线打开、邮件预览或净化器去掉
// 脚本时仍然可用；打印时目录与筛选条隐藏。文案跟随界面语言。

import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/utils/html_report.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _report() => {
      'reportSchemaVersion': 16,
      'generatedAt': '2026-11-29T12:00:00.000Z',
      'inputArtifact': {
        'fileName': 'demo.ipa',
        'sizeBytes': 2048,
        'sha256': 'abc',
      },
      'application': {
        'platform': 'ios',
        'appName': 'Interactive Demo',
        'packageId': 'com.demo',
        'version': '1.0',
      },
      'securitySummary': {
        'counts': {'p1': 1, 'p2': 1, 'info': 1},
        'coverageGapCount': 1,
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
          'finding': 'Photo access with upload',
        },
        {
          'ruleId': 'IOS-CAMERA',
          'severity': 'p2',
          'confidence': 'confirmed',
          'finding': 'Camera usage description',
        },
        {
          'ruleId': 'IOS-INFO',
          'severity': 'info',
          'confidence': 'unknown',
          'finding': 'Informational clue',
        },
      ],
      'coverage': {
        'entries': [
          {
            'id': 'ios.infoPlist',
            'status': 'covered',
            'covered': 1,
            'limit': 1,
          },
        ],
        'limitationsLocalized': ['Only static evidence was examined.'],
      },
      'network': {
        'clues': [
          {
            'type': 'domain',
            'value': 'example.com',
            'sourcePath': 'Info.plist',
          },
        ],
      },
      'security': {
        'artifacts': {'totalEntries': 10, 'inventoriedEntries': 2},
        'loadGraph': {
          'nodes': [
            {'id': 'a'},
          ],
          'edges': <Object>[],
        },
      },
    };

void main() {
  test('中文界面：目录、折叠标题与筛选标签都本地化', () async {
    await LocaleSettings.setLocaleRaw('zh-CN');
    final zh = t;
    final html = HtmlReport.render(_report(), zh);

    // 目录：锚点用稳定 id，文字用本地化小节名，顺序与正文一致。
    final nav = html.substring(
      html.indexOf('<nav class="toc">'),
      html.indexOf('</nav>'),
    );
    final expected = [
      ('#capability-overview', zh.security.capability_overview),
      ('#capability-aggregate', zh.security.capability_aggregate_title),
      ('#findings', zh.html_report.findings),
      ('#coverage', zh.html_report.coverage),
      ('#limitations', zh.security.limitations),
      ('#network', zh.html_report.network),
      ('#structure', zh.html_report.structure),
    ];
    var last = -1;
    for (final (anchor, label) in expected) {
      final link = '<a href="$anchor">$label</a>';
      final at = nav.indexOf(link);
      expect(at, greaterThan(last), reason: '$anchor 应在目录里且顺序正确');
      last = at;
      expect(
        html,
        contains('<details class="section" id="${anchor.substring(1)}" open>'),
      );
    }

    // 折叠标题：`<details open>` 包住原来的 `<h2>`，默认展开。
    expect(
      html,
      contains(
        '<details class="section" id="findings" open>'
        '<summary><h2>${zh.html_report.findings}</h2></summary>',
      ),
    );

    // 严重度筛选：单选按钮 + 计数标签，行带 data-sev。
    expect(
      html,
      contains(
          '<label for="sev-filter-all">${zh.html_report.filter_all} (3)</label>'),
    );
    expect(
      html,
      contains(
        '<label for="sev-filter-high">${zh.html_report.stat_high} (1)</label>',
      ),
    );
    expect(
      html,
      contains(
        '<label for="sev-filter-review">${zh.html_report.stat_review} (1)</label>',
      ),
    );
    expect(
      html,
      contains(
        '<label for="sev-filter-info">${zh.html_report.stat_info} (1)</label>',
      ),
    );
    expect(html, contains('<tr data-sev="high"><td class="high">P1</td>'));
    expect(html, contains('<table class="findings">'));

    // 不引入脚本与外部资源；打印时隐藏目录与筛选条。
    expect(html, isNot(contains('<script')));
    expect(html, isNot(contains('http://')));
    expect(html, isNot(contains('https://')));
    expect(html, contains('@media print{.toc,.filters{display:none}}'));
  });

  test('英文界面：筛选标签是英文文案（与 CLI 渲染一致）', () async {
    await LocaleSettings.setLocaleRaw('en');
    final en = t;
    final html = HtmlReport.render(_report(), en);
    expect(html, contains('<label for="sev-filter-all">All (3)</label>'));
    expect(html, contains('<label for="sev-filter-high">HIGH (1)</label>'));
    expect(html, contains('<label for="sev-filter-review">REVIEW (1)</label>'));
    expect(html, contains('<label for="sev-filter-info">INFO (1)</label>'));
    expect(html, contains('<a href="#findings">Findings</a>'));
  });

  test('空报告：目录只列实际存在的小节，不出现筛选条', () async {
    await LocaleSettings.setLocaleRaw('zh-CN');
    final zh = t;
    final html = HtmlReport.render(const {
      'reportSchemaVersion': 16,
      'findings': <Object>[],
    }, zh);
    expect(
        html, contains('<a href="#findings">${zh.html_report.findings}</a>'));
    expect(
        html, contains('<a href="#coverage">${zh.html_report.coverage}</a>'));
    expect(html, isNot(contains('href="#limitations"')));
    // GUI 始终渲染网络与结构小节（空数据也写明「没有提取到」）。
    expect(html, contains('href="#network"'));
    expect(html, contains('href="#structure"'));
    expect(html, isNot(contains('id="sev-filter-all"')));
    expect(html, isNot(contains('class="filter-scope"')));
    expect(html, contains('<details class="section" id="findings" open>'));
  });
}
