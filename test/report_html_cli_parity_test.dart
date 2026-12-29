// CLI `--format html` 与 GUI 导出的 HTML 报告：同一份 v16 报告形状下，
// 英文界面导出与 CLI 渲染必须**逐字节一致**。
//
// 两个渲染器仍是两套代码（GUI 在 app 包、依赖 Flutter 翻译栈；CLI 在
// `packages/app_analysis`，不依赖 Flutter），但章节、表头、统计卡片分组、
// 发现项列、证据截断、覆盖量口径、样式表与页脚文案都要对齐。任何一边
// 单方面改了标记或口径，这里会红。
//
// 注意：CLI 独有的分节（权限 / 组件 / 漏洞 / 敏感信息 / Artifact 附加字段）
// 在 GUI 报告里没有对应数据，本夹具不包含它们，因此两边输出应完全相同。

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/utils/html_report.dart';
import 'package:app_analysis/app_analysis.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _report() => {
      'reportSchemaVersion': ReportSchema.version,
      'generatedAt': '2026-11-29T12:00:00.000Z',
      'inputArtifact': {
        'fileName': 'demo.ipa',
        'sizeBytes': 2 * 1024 * 1024,
        'sha256': 'a' * 64,
      },
      'application': {
        'platform': 'ios',
        'appName': 'Parity Demo',
        'packageId': 'com.parity.demo',
        'version': '1.2.3',
      },
      'securitySummary': {
        'counts': {'p1': 1, 'p2': 1, 'info': 1, 'unknown': 1},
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
        {
          'label': 'Photo library',
          'severity': 'P2',
          'count': 1,
          'rules': ['IOS-RULE-C'],
        },
      ],
      'findings': [
        {
          'ruleId': 'IOS-RULE-C',
          'severity': 'p1',
          'confidence': 'suspected',
          'finding': 'RAW-FINDING',
          'findingLocalized': 'Photo library access combined with upload API',
          'recommendationLocalized': 'Review the upload path manually.',
          'verificationLocalized': 'Capture traffic while selecting a photo.',
          'limitationLocalized': 'Static clues only.',
          'evidence': [
            for (var i = 0; i < 8; i++)
              {
                'source': 'infoPlist',
                'sourceLocalized': 'Info.plist',
                'location': 'Info.plist key $i',
                'detail': 'detail $i',
              },
          ],
        },
        {
          'ruleId': 'IOS-CAMERA',
          'severity': 'p2',
          'confidence': 'confirmed',
          'finding': 'Camera usage description declared',
          'evidence': <Object>[],
        },
        {
          'ruleId': 'IOS-INFO',
          'severity': 'info',
          'confidence': 'independentCapability',
          'finding': 'Info <b>only</b>',
          'evidence': [
            {
              'source': 'machoSymbol',
              'sourceLocalized': 'Mach-O symbols',
              'location': '__TEXT',
              'detail': 'AVCaptureDevice',
            },
          ],
        },
        {
          'ruleId': 'IOS-UNKNOWN',
          'severity': 'unknown',
          'confidence': 'unknown',
          'finding': 'Unknown severity',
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
          {
            'id': 'ios.signature',
            'status': 'notApplicable',
            'dimensionLocalized': 'Signature',
            'statusLocalized': 'Not applicable',
          },
        ],
        'limitationsLocalized': [
          'Only static evidence was examined.',
          'Signature verification is performed separately by codesign.',
        ],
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
  test('同一份报告形状：英文界面 GUI 导出与 CLI 渲染逐字节一致', () async {
    await LocaleSettings.setLocaleRaw('en');
    final report = _report();
    final gui = HtmlReport.render(report, t);
    final cli = ReportHtml.render(report);

    expect(cli, equals(gui));
    expect(cli, contains('<html lang="en">'));
    expect(cli, contains('<td class="high">P1</td>'));
    expect(cli, contains('<div class="note">2 more</div>'));
    expect(cli, contains('No itemized evidence'));
    expect(cli, isNot(contains('RAW-FINDING')));
    expect(cli, isNot(contains('RAW-OFFLINE')));
  });
}
