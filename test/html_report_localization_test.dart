// HTML 报告的本地化与能力视图。
//
// 此前 HTML 报告：
// - 表头是**硬编码中文**（英文界面导出也是「严重度 / 维度 / 类型」）；
// - 发现项直接印 JSON 里的英文回退正文，中文界面导出成中英混排；
// - 没有 Markdown 里已有的能力视图，也没有建议 / 验证路径 / 局限。
// 本文件钉住：
// 1. 表头走 i18n，中英文界面各自正确；
// 2. 发现项用呈现层本地化文本（`findingText` 等），不是引擎英文回退；
// 3. 能力视图与 Markdown 同口径（排除 isMeta、少于两个主题不渲染）；
// 4. JSON 契约不受影响（不出现 `findingLocalized` / `capabilitySummary`）；
// 5. 本地化文本与回退文本都仍然转义。

import 'dart:convert';

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/models/analysis/package_analysis_result.dart';
import 'package:apk_info_tool/utils/analysis_report.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ipa_parser/ipa_parser.dart';

final DateTime _at = DateTime.utc(2026, 12, 23, 12, 0, 0);

SecurityFinding _finding({
  required String ruleId,
  SecurityCategory category = SecurityCategory.dataExfiltration,
  SecuritySeverity severity = SecuritySeverity.p1,
  SecurityConfidence confidence = SecurityConfidence.suspected,
  bool isMeta = false,
  String? messageCode,
  String? recommendationCode,
  String? limitationCode,
  String finding = 'RAW-FINDING',
  String recommendation = 'RAW-RECOMMENDATION',
  String? limitation,
}) =>
    SecurityFinding(
      ruleId: ruleId,
      platform: SecurityPlatform.ios,
      category: category,
      severity: severity,
      confidence: confidence,
      finding: finding,
      evidence: const [],
      recommendation: recommendation,
      limitation: limitation,
      messageCode: messageCode,
      recommendationCode: recommendationCode,
      limitationCode: limitationCode,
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
        coverage: const AnalysisCoverage(entries: [
          CoverageEntry(
            id: 'ios.infoPlist',
            status: CoverageStatus.covered,
            covered: 1,
            limit: 1,
          ),
        ]),
        network: const NetworkFacts(
          clues: [
            NetworkClue(
              id: 'nc_1',
              type: NetworkClueType.domain,
              value: 'example.com',
              sourcePath: 'x',
            ),
          ],
          derivedClues: [
            DerivedNetworkClue(
              id: 'dc_1',
              type: NetworkClueType.domain,
              value: 'hidden.example.com',
              encoding: NetworkDecodeEncoding.base64,
              sourceSnippet: 'aGVsbG8=',
            ),
          ],
        ),
      ),
    );

/// HTML 渲染会转义 `/` 等字符；比较文案时用同一规则。
String _esc(String s) => const HtmlEscape().convert(s);

List<SecurityFinding> _findings() => [
      // 有 messageCode / recommendationCode / limitationCode：本地化文本
      // 与英文回退不同，能证明 HTML 用的是本地化文本。
      _finding(
        ruleId: 'IOS-RULE-C',
        messageCode: 'ios.rule_c',
        recommendationCode: 'ios.rule_c.manual_review',
        limitationCode: 'ios.rule_c.limitation',
      ),
      _finding(
        ruleId: 'IOS-CAMERA',
        category: SecurityCategory.photoAccess,
        severity: SecuritySeverity.info,
        confidence: SecurityConfidence.confirmed,
        finding: 'RAW-CAMERA',
        recommendation: 'RAW-CAMERA-REC',
      ),
      // 元信息：不能进能力视图。
      _finding(
        ruleId: 'IOS-SCAN-COVERAGE',
        severity: SecuritySeverity.info,
        confidence: SecurityConfidence.unknown,
        isMeta: true,
        finding: 'RAW-META',
        recommendation: 'RAW-META-REC',
      ),
    ];

void main() {
  final zh = AppLocale.zhCn.translations;
  final en = AppLocale.en.translations;

  test('中文界面：表头、发现项、建议、验证路径、局限都本地化', () {
    final findings = _findings();
    final html = AnalysisReport.renderHtml(
      _result(findings),
      zh,
      generatedAt: _at,
    );

    for (final header in [
      zh.html_report.col_severity,
      zh.html_report.col_rule,
      zh.html_report.col_finding,
      zh.html_report.col_evidence,
      zh.html_report.col_dimension,
      zh.html_report.col_status,
      zh.html_report.col_coverage,
      zh.html_report.col_note,
    ]) {
      expect(html, contains('<th>${_esc(header)}</th>'));
    }

    final f1 = findings.first;
    final localized = AnalysisReport.findingText(f1, zh);
    expect(localized, isNot('RAW-FINDING'));
    expect(html, contains(_esc(localized)));
    expect(html, isNot(contains('RAW-FINDING')));

    final rec = AnalysisReport.recommendationText(f1, zh);
    expect(rec, isNot('RAW-RECOMMENDATION'));
    expect(html, contains(_esc(rec)));
    expect(html, isNot(contains('RAW-RECOMMENDATION')));

    final verification = AnalysisReport.verificationText(f1, zh);
    expect(verification, isNotNull);
    expect(html, contains(zh.security.verify.title));
    expect(html, contains(_esc(verification!)));

    final limitation = AnalysisReport.limitationText(f1, zh);
    expect(limitation, isNotNull);
    expect(html, contains(_esc(limitation!)));
  });

  test('能力视图与 Markdown 同口径：排除元信息，按主题聚合', () {
    final findings = _findings();
    final html = AnalysisReport.renderHtml(
      _result(findings),
      zh,
      generatedAt: _at,
    );
    final heading = '<h2>${zh.security.capability_overview}</h2>';
    final start = html.indexOf(heading);
    expect(start, isNonNegative, reason: 'HTML 应有能力概览一节');
    final next = html.indexOf('<h2>', start + heading.length);
    final section = html.substring(start, next < 0 ? html.length : next);

    expect(section, contains(zh.security.capability_theme));
    expect(section, contains(_esc(zh.security.categories.dataExfiltration)));
    expect(section, contains(_esc(zh.security.categories.photoAccess)));
    expect(section, contains('IOS-RULE-C'));
    expect(section, contains('IOS-CAMERA'));
    expect(section, isNot(contains('IOS-SCAN-COVERAGE')),
        reason: '元信息不能算进能力视图');
    expect(section, contains('<td>1</td>'),
        reason: 'dataExfiltration 只有 1 条真发现（meta 不计入）');

    final md = AnalysisReport.render(_result(findings), zh, generatedAt: _at);
    expect(md, contains(zh.security.capability_overview));
    expect(
      md,
      contains(
        '| ${zh.security.categories.dataExfiltration} | 1 | IOS-RULE-C |',
      ),
    );
  });

  test('只有一个主题时 HTML 也不渲染能力视图', () {
    final single = _result([_findings()[1]]);
    final html = AnalysisReport.renderHtml(single, zh, generatedAt: _at);
    expect(html, isNot(contains(zh.security.capability_overview)));
  });

  test('英文界面：表头与发现项是英文，不混入中文表头', () {
    final findings = _findings();
    final html = AnalysisReport.renderHtml(
      _result(findings),
      en,
      generatedAt: _at,
    );
    expect(html, contains('<th>${_esc(en.html_report.col_severity)}</th>'));
    expect(html, contains('<th>${_esc(en.html_report.col_dimension)}</th>'));
    expect(html, contains('<th>${_esc(en.html_report.col_encoding)}</th>'));
    expect(html, isNot(contains('<th>严重度</th>')));
    expect(html, isNot(contains('<th>维度</th>')));
    expect(html, isNot(contains('<th>解码方式</th>')));
    expect(html, contains(en.security.capability_overview));
    expect(
      html,
      contains(_esc(AnalysisReport.findingText(findings.first, en))),
    );
  });

  test('JSON 契约不受影响：不出现仅用于 HTML 渲染的字段', () {
    final json = AnalysisReport.renderJson(
      _result(_findings()),
      generatedAt: _at,
      t: zh,
    );
    expect(json, contains('RAW-FINDING'));
    expect(json, isNot(contains('findingLocalized')));
    expect(json, isNot(contains('recommendationLocalized')));
    expect(json, isNot(contains('verificationLocalized')));
    expect(json, isNot(contains('capabilitySummary')));
    expect(jsonDecode(json)['reportSchemaVersion'], 16);
  });

  test('本地化文本与回退文本都仍然转义', () {
    final evil = _finding(
      ruleId: 'IOS-RULE-X',
      finding: '<script>alert(1)</script>',
      recommendation: '<img src=x onerror=alert(2)>',
      limitation: '<b>lim</b>',
    );
    final html = AnalysisReport.renderHtml(
      _result([evil]),
      zh,
      generatedAt: _at,
    );
    expect(html, isNot(contains('<script>alert')));
    expect(html, isNot(contains('<img src=x')));
    expect(html, contains('&lt;script&gt;'));
    expect(html, contains('&lt;img src=x'));
  });
}
