// 跨主题「能力聚合」：规则命中 → 能力（无障碍 / 剪贴板 / 相册 / 上传…）。
//
// 与按主题的「能力视图」分工：主题视图按引擎 `category` 计数；能力聚合按
// 「涉及的能力」归并 —— 同一能力被多条规则提到时合并成一行。本文件钉住：
// 1. 组合规则的 `sources` 决定实际来源，不把未提到的来源算上；
// 2. 同一能力跨规则合并、等级取最高、规则去重；
// 3. `isMeta` 不参与聚合；少于两项能力不渲染；
// 4. Android 权限规则按权限短名归到能力；
// 5. Markdown / HTML 输出同一份聚合，位于能力视图之后，中英本地化；
// 6. JSON 契约不混入渲染用的 `capabilityAggregate`；
// 7. 六语言能力标签非空且不回退枚举名。

import 'dart:convert';

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/models/analysis/package_analysis_result.dart';
import 'package:apk_info_tool/utils/analysis_report.dart';
import 'package:apk_info_tool/utils/capability_aggregation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ipa_parser/ipa_parser.dart';

final DateTime _at = DateTime.utc(2026, 12, 29, 12, 0, 0);

SecurityFinding _finding({
  required String ruleId,
  SecurityPlatform platform = SecurityPlatform.ios,
  SecurityCategory category = SecurityCategory.dataExfiltration,
  SecuritySeverity severity = SecuritySeverity.p1,
  SecurityConfidence confidence = SecurityConfidence.suspected,
  bool isMeta = false,
  Map<String, Object> messageArgs = const {},
  List<SecurityEvidence> evidence = const [],
}) =>
    SecurityFinding(
      ruleId: ruleId,
      platform: platform,
      category: category,
      severity: severity,
      confidence: confidence,
      finding: 'RAW-FINDING',
      evidence: evidence,
      recommendation: 'RAW-RECOMMENDATION',
      messageArgs: messageArgs,
      isMeta: isMeta,
    );

PackageAnalysisResult _result(List<SecurityFinding> findings) =>
    PackageAnalysisResult(
      platform: PackagePlatform.ios,
      fileName: const FieldValue<String>.extracted(
        'x.ipa',
        source: FieldSource.fileSystem,
      ),
      fileSize: const FieldValue<int>.extracted(
        1,
        source: FieldSource.fileSystem,
      ),
      ios: IosPackageInfo(container: const IpaContainer()),
      security: SecurityAnalysisResult(
        engineVersion: 'e',
        rulesVersion: 'r',
        findings: findings,
        coverage: const AnalysisCoverage(entries: []),
        network: const NetworkFacts(),
      ),
    );

/// 语言包是 deferred 的：必须 await `setLocaleRaw` 再取 `t`。
Future<Translations> _useLocale(String raw) async {
  await LocaleSettings.setLocaleRaw(raw);
  return t;
}

/// 带 sources 的复合发现（模拟引擎产出的 RULE-B / RULE-C）。
List<SecurityFinding> _iosPipeline() => [
      _finding(
        ruleId: 'IOS-CAMERA',
        category: SecurityCategory.photoAccess,
        severity: SecuritySeverity.p3,
        confidence: SecurityConfidence.independentCapability,
      ),
      _finding(
        ruleId: 'IOS-PHOTO-LIBRARY',
        category: SecurityCategory.photoAccess,
        severity: SecuritySeverity.p3,
        confidence: SecurityConfidence.independentCapability,
      ),
      _finding(
        ruleId: 'IOS-RULE-B',
        category: SecurityCategory.ocrImage,
        severity: SecuritySeverity.p2,
        messageArgs: const {
          'sources': ['photo_library', 'camera'],
        },
      ),
      _finding(
        ruleId: 'IOS-RULE-C',
        severity: SecuritySeverity.p1,
        messageArgs: const {
          'sources': ['photo_library', 'camera'],
        },
      ),
    ];

void main() {
  test('组合规则按 sources 归并，不把未提到的来源算上', () {
    final hits = aggregateCapabilities([
      _finding(
        ruleId: 'ANDROID-RULE-G',
        platform: SecurityPlatform.android,
        severity: SecuritySeverity.p2,
        messageArgs: const {
          'sources': ['contacts', 'sms'],
        },
      ),
    ]);
    final byKey = {for (final hit in hits) hit.capability: hit};
    expect(
        byKey.keys,
        containsAll(<AppCapability>[
          AppCapability.contacts,
          AppCapability.sms,
          AppCapability.networkUpload,
        ]));
    // 静态映射只有 networkUpload；sources 才决定通讯录 / 短信。
    expect(byKey.containsKey(AppCapability.location), isFalse);
    expect(byKey.containsKey(AppCapability.deviceIdentity), isFalse);
    expect(byKey[AppCapability.contacts]!.highestSeverity, SecuritySeverity.p2);
    expect(byKey[AppCapability.contacts]!.rules, ['ANDROID-RULE-G']);
    expect(byKey[AppCapability.contacts]!.count, 1);
  });

  test('同一能力跨规则合并：等级取最高、规则去重、按等级与条数排序', () {
    final hits = aggregateCapabilities(_iosPipeline());
    final byKey = {for (final hit in hits) hit.capability: hit};

    final photos = byKey[AppCapability.photoLibrary]!;
    expect(photos.highestSeverity, SecuritySeverity.p1);
    expect(photos.count, 3);
    // `IOS-CAMERA` 只归到相机；RULE-B / C 的 sources 同时给出相册与相机。
    expect(photos.rules, ['IOS-PHOTO-LIBRARY', 'IOS-RULE-B', 'IOS-RULE-C']);

    final camera = byKey[AppCapability.camera]!;
    expect(camera.highestSeverity, SecuritySeverity.p1);
    expect(camera.count, 3);
    expect(camera.rules, ['IOS-CAMERA', 'IOS-RULE-B', 'IOS-RULE-C']);

    final ocr = byKey[AppCapability.ocr]!;
    expect(ocr.highestSeverity, SecuritySeverity.p1);
    expect(ocr.count, 2);
    expect(ocr.rules, ['IOS-RULE-B', 'IOS-RULE-C']);

    final upload = byKey[AppCapability.networkUpload]!;
    expect(upload.count, 1);
    expect(upload.rules, ['IOS-RULE-C']);

    // 全部 P1：条数多的在前。
    expect(
      hits.map((h) => h.capability).toList(),
      [
        AppCapability.photoLibrary,
        AppCapability.camera,
        AppCapability.ocr,
        AppCapability.networkUpload,
      ],
    );
  });

  test('isMeta 不参与聚合；只有一项能力时返回空', () {
    // 权限规则给出相机能力，RULE-F（否定结论）是元信息 —— 不能被算成
    // 「网络上传」，否则「未发现上传」会撑出一项能力。
    expect(
      aggregateCapabilities([
        _finding(
          ruleId: 'ANDROID-PERMISSION-CAMERA',
          platform: SecurityPlatform.android,
          category: SecurityCategory.photoAccess,
          severity: SecuritySeverity.info,
          confidence: SecurityConfidence.confirmed,
        ),
        _finding(
          ruleId: 'ANDROID-RULE-F',
          platform: SecurityPlatform.android,
          severity: SecuritySeverity.info,
          isMeta: true,
        ),
      ]),
      isEmpty,
    );
  });

  test('Android 权限规则按权限短名归到能力', () {
    final hits = aggregateCapabilities([
      _finding(
        ruleId: 'ANDROID-PERMISSION-CAMERA',
        platform: SecurityPlatform.android,
        category: SecurityCategory.photoAccess,
        severity: SecuritySeverity.info,
        confidence: SecurityConfidence.confirmed,
      ),
      _finding(
        ruleId: 'ANDROID-PERMISSION-RECORD_AUDIO',
        platform: SecurityPlatform.android,
        severity: SecuritySeverity.p2,
        confidence: SecurityConfidence.confirmed,
      ),
      _finding(
        ruleId: 'ANDROID-PERMISSION-READ_CONTACTS',
        platform: SecurityPlatform.android,
        severity: SecuritySeverity.p2,
        confidence: SecurityConfidence.confirmed,
      ),
      // 未编目权限不参与能力聚合。
      _finding(
        ruleId: 'ANDROID-PERMISSION-UNCATEGORIZED',
        platform: SecurityPlatform.android,
        severity: SecuritySeverity.info,
        confidence: SecurityConfidence.confirmed,
      ),
    ]);
    final keys = hits.map((h) => h.capability).toSet();
    expect(keys, {
      AppCapability.camera,
      AppCapability.microphone,
      AppCapability.contacts,
    });
  });

  test('Markdown：能力聚合表位于能力视图之后，中英本地化', () async {
    final zh = await _useLocale('zh-CN');
    final md = AnalysisReport.render(
      _result(_iosPipeline()),
      zh,
      generatedAt: _at,
    );
    final overviewAt = md.indexOf('### ${zh.security.capability_overview}');
    final aggregateAt =
        md.indexOf('### ${zh.security.capability_aggregate_title}');
    expect(overviewAt, isNonNegative);
    expect(aggregateAt, greaterThan(overviewAt));

    final section = md.substring(
      aggregateAt,
      md.indexOf('\n### ', aggregateAt + 4) == -1
          ? md.length
          : md.indexOf('\n### ', aggregateAt + 4),
    );
    expect(
        section, contains('| ${zh.security.capability_column_capability} |'));
    expect(section, contains('| 相册与存储 | P1 | 3 |'));
    expect(
      section,
      contains(
          '| 相册与存储 | P1 | 3 | IOS-PHOTO-LIBRARY, IOS-RULE-B, IOS-RULE-C |'),
    );
    expect(section, contains('| 相机 | P1 | 3 |'));
    expect(section, contains('| 文字识别（OCR） | P1 | 2 |'));
    expect(section, contains('| 网络上传 | P1 | 1 |'));
    expect(section, contains(zh.security.capability_aggregate_hint));
    // 不出现枚举名。
    expect(section, isNot(contains('photoLibrary')));

    final en = await _useLocale('en');
    final enMd = AnalysisReport.render(
      _result(_iosPipeline()),
      en,
      generatedAt: _at,
    );
    expect(enMd, contains('### ${en.security.capability_aggregate_title}'));
    expect(enMd, contains('| Photos & storage | P1 | 3 |'));
    expect(enMd, contains('| Network upload | P1 | 1 |'));
    await _useLocale('en');
  });

  test('HTML 渲染同一份聚合；JSON 契约不混入渲染字段', () async {
    final zh = await _useLocale('zh-CN');
    final result = _result(_iosPipeline());
    final html = AnalysisReport.renderHtml(result, zh, generatedAt: _at);
    expect(
        html, contains('<h2>${zh.security.capability_aggregate_title}</h2>'));
    expect(html, contains('<td>相册与存储</td><td>P1</td><td>3</td>'));
    expect(html, contains('<td>网络上传</td><td>P1</td><td>1</td>'));
    expect(html, contains(zh.security.capability_aggregate_hint));
    expect(html, isNot(contains('<td>photoLibrary</td>')));

    final json =
        jsonDecode(AnalysisReport.renderJson(result, generatedAt: _at, t: zh))
            as Map<String, dynamic>;
    expect(json.containsKey('capabilityAggregate'), isFalse);
    await _useLocale('en');
  });

  test('六语言能力标签非空且不回退枚举名', () async {
    for (final locale in ['zh-CN', 'zh-HK', 'zh-TW', 'en', 'ja', 'ko']) {
      final tr = await _useLocale(locale);
      for (final capability in AppCapability.values) {
        final label = capabilityLabel(capability, tr);
        expect(label, isNotEmpty, reason: '$locale ${capability.name}');
        expect(label, isNot(capability.name),
            reason: '$locale ${capability.name}');
      }
    }
    await _useLocale('en');
  });
}
