// HTML 报告的本地化与能力视图。
//
// 此前 HTML 报告：
// - 表头是**硬编码中文**（英文界面导出也是「严重度 / 维度 / 类型」）；
// - 发现项直接印 JSON 里的英文回退正文，中文界面导出成中英混排；
// - 没有 Markdown 里已有的能力视图，也没有建议 / 验证路径 / 局限；
// - 统计卡片读不存在的 `counts['high']` / `counts['review']`，恒为 0；
// - 覆盖表的维度列是机器 id、状态是枚举名、说明是英文回退；
// - `<html lang>` 固定 `zh-CN`，卡片标签固定英文。
// 本文件钉住：
// 1. 表头 / 卡片 / 覆盖表 / 置信度走 i18n，中英文界面各自正确；
// 2. 发现项用呈现层本地化文本（`findingText` 等），不是引擎英文回退；
// 3. 能力视图与 Markdown 同口径（排除 isMeta、少于两个主题不渲染）；
// 4. 统计卡片与概览页同口径（p0+p1 高危、p2+p3 待复核、其余信息）；
// 5. `<html lang>` 跟随语言包；覆盖量与 Markdown 同口径（无法量化显示 `—`）；
// 6. 引擎方法论局限在 HTML 中本地化呈现；
// 7. JSON 契约不受影响（不出现仅用于渲染的本地化字段）；
// 8. 本地化文本与回退文本都仍然转义。

import 'dart:convert';

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/models/analysis/package_analysis_result.dart';
import 'package:apk_info_tool/utils/analysis_report.dart';
import 'package:apk_info_tool/utils/html_report.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ipa_parser/ipa_parser.dart';

final DateTime _at = DateTime.utc(2026, 12, 23, 12, 0, 0);

SecurityFinding _finding({
  required String ruleId,
  SecurityPlatform platform = SecurityPlatform.ios,
  SecurityCategory category = SecurityCategory.dataExfiltration,
  SecuritySeverity severity = SecuritySeverity.p1,
  SecurityConfidence confidence = SecurityConfidence.suspected,
  bool isMeta = false,
  String? messageCode,
  Map<String, Object> messageArgs = const {},
  String? recommendationCode,
  String? limitationCode,
  String finding = 'RAW-FINDING',
  String recommendation = 'RAW-RECOMMENDATION',
  String? limitation,
  List<SecurityEvidence> evidence = const [],
}) =>
    SecurityFinding(
      ruleId: ruleId,
      platform: platform,
      category: category,
      severity: severity,
      confidence: confidence,
      finding: finding,
      evidence: evidence,
      recommendation: recommendation,
      limitation: limitation,
      messageCode: messageCode,
      messageArgs: messageArgs,
      recommendationCode: recommendationCode,
      limitationCode: limitationCode,
      isMeta: isMeta,
    );

PackageAnalysisResult _result(
  List<SecurityFinding> findings, {
  List<CoverageEntry> coverageEntries = const [
    CoverageEntry(
      id: 'ios.infoPlist',
      status: CoverageStatus.covered,
      covered: 1,
      limit: 1,
    ),
  ],
  List<AnalysisNote> limitations = const [],
}) =>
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
        limitations: limitations,
        coverage: AnalysisCoverage(entries: coverageEntries),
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

/// 语言包是 deferred（懒加载）的：必须 await `setLocaleRaw` 再取 `t`。
/// 直接 `AppLocale.zhCn.translations` 在未加载时会**静默回退成英文**，
/// 断言两边都是英文，等于没测本地化。
Future<Translations> _useLocale(String raw) async {
  await LocaleSettings.setLocaleRaw(raw);
  return t;
}

void main() {
  test('中文界面：表头、发现项、建议、验证路径、局限都本地化', () async {
    final zh = await _useLocale('zh-CN');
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

  test('能力视图与 Markdown 同口径：排除元信息，按主题聚合', () async {
    final zh = await _useLocale('zh-CN');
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

  test('只有一个主题时 HTML 也不渲染能力视图', () async {
    final zh = await _useLocale('zh-CN');
    final single = _result([_findings()[1]]);
    final html = AnalysisReport.renderHtml(single, zh, generatedAt: _at);
    expect(html, isNot(contains(zh.security.capability_overview)));
  });

  test('英文界面：表头与发现项是英文，不混入中文表头', () async {
    final en = await _useLocale('en');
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

  test('JSON 契约不受影响：不出现仅用于 HTML 渲染的字段', () async {
    final zh = await _useLocale('zh-CN');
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
    expect(json, isNot(contains('dimensionLocalized')));
    expect(json, isNot(contains('statusLocalized')));
    expect(json, isNot(contains('noteLocalized')));
    expect(json, isNot(contains('limitationsLocalized')));
    expect(json, isNot(contains('sourceLocalized')));
    expect(json, isNot(contains('typeLocalized')));
    expect(json, isNot(contains('encodingLocalized')));
    expect(json, isNot(contains('ratioText')));
    expect(json, contains('"id": "ios.infoPlist"'));
    expect(jsonDecode(json)['reportSchemaVersion'], 16);
  });

  test('HTML lang 跟随界面语言', () async {
    final expected = {
      'zh-CN': 'zh-CN',
      'zh-HK': 'zh-HK',
      'zh-TW': 'zh-TW',
      'en': 'en',
      'ja': 'ja',
      'ko': 'ko',
    };
    for (final entry in expected.entries) {
      final tr = await _useLocale(entry.key);
      final html = AnalysisReport.renderHtml(
        _result(_findings()),
        tr,
        generatedAt: _at,
      );
      expect(
        html,
        contains('<html lang="${entry.value}">'),
        reason: '${entry.key} 的 html lang 应为 ${entry.value}',
      );
    }
  });

  test('统计卡片：p0+p1 归高危，p2+p3 归待复核，其余归信息', () async {
    final zh = await _useLocale('zh-CN');
    final findings = [
      _finding(ruleId: 'R-P0', severity: SecuritySeverity.p0),
      _finding(ruleId: 'R-P1A', severity: SecuritySeverity.p1),
      _finding(ruleId: 'R-P1B', severity: SecuritySeverity.p1),
      _finding(ruleId: 'R-P2', severity: SecuritySeverity.p2),
      _finding(ruleId: 'R-P3', severity: SecuritySeverity.p3),
      _finding(ruleId: 'R-INFO', severity: SecuritySeverity.info),
      _finding(ruleId: 'R-UNKNOWN', severity: SecuritySeverity.unknown),
    ];
    final html = AnalysisReport.renderHtml(
      _result(findings),
      zh,
      generatedAt: _at,
    );
    expect(
      html,
      contains('<div class="num">3</div>'
          '<div class="label">${_esc(zh.html_report.stat_high)}</div>'),
      reason: 'p0 + p1 = 3',
    );
    expect(
      html,
      contains('<div class="num">2</div>'
          '<div class="label">${_esc(zh.html_report.stat_review)}</div>'),
      reason: 'p2 + p3 = 2',
    );
    expect(
      html,
      contains('<div class="num">2</div>'
          '<div class="label">${_esc(zh.html_report.stat_info)}</div>'),
      reason: 'info + unknown = 2',
    );
    // 结构卡片的标签同样本地化，不再是固定英文。
    expect(html, contains(_esc(zh.html_report.stat_zip_entries)));
    expect(html, contains(_esc(zh.html_report.stat_security_artifacts)));
    expect(html, contains(_esc(zh.html_report.stat_load_nodes)));
    expect(html, contains(_esc(zh.html_report.stat_load_edges)));
  });

  test('发现项严重度与置信度本地化，严重度 class 命中样式', () async {
    final zh = await _useLocale('zh-CN');
    final findings = _findings();
    final html = AnalysisReport.renderHtml(
      _result(findings),
      zh,
      generatedAt: _at,
    );
    // 第一条：p1 + suspected。
    expect(html, contains('<td class="high">P1</td>'));
    expect(
        html,
        contains(
            '<span class="tag">${_esc(zh.security.confidence_suspected)}</span>'));
    // 第二条：info + confirmed。
    expect(html, contains('<td class="info">INFO</td>'));
    expect(
        html,
        contains(
            '<span class="tag">${_esc(zh.security.confidence_confirmed)}</span>'));
    expect(html, isNot(contains('<span class="tag">suspected</span>')));
    expect(html, isNot(contains('<span class="tag">confirmed</span>')));
  });

  test('覆盖表：维度 / 状态 / 说明 / 覆盖量都本地化，不出现机器 id 或英文回退', () async {
    final zh = await _useLocale('zh-CN');
    const assetsEntry = CoverageEntry(
      id: 'ios.assets',
      status: CoverageStatus.partial,
      covered: 1,
      limit: 2,
      noteCode: 'ios.assets.indexed',
      noteArgs: {'renditions': 1, 'assets': 2},
      note: 'RAW-NOTE',
    );
    const signatureEntry = CoverageEntry(
      id: 'ios.signature',
      status: CoverageStatus.notApplicable,
    );
    final html = AnalysisReport.renderHtml(
      _result(
        _findings(),
        coverageEntries: const [
          CoverageEntry(
            id: 'ios.infoPlist',
            status: CoverageStatus.covered,
            covered: 1,
            limit: 1,
          ),
          assetsEntry,
          signatureEntry,
        ],
      ),
      zh,
      generatedAt: _at,
    );

    expect(
      html,
      contains('<tr><td>${_esc(zh.coverage.dimensions.ios_infoPlist)}</td>'
          '<td>${_esc(zh.coverage.covered)}</td>'),
    );
    expect(html, contains('<td>${_esc('1/1')}</td>'));

    expect(
      html,
      contains('<tr><td>${_esc(zh.coverage.dimensions.ios_assets)}</td>'
          '<td>${_esc(zh.coverage.partial)}</td>'),
    );
    expect(html, contains('<td>${_esc('1/2')}</td>'));
    final note = AnalysisReport.coverageNote(assetsEntry, zh);
    expect(note, isNotNull);
    expect(note, isNot('RAW-NOTE'));
    expect(html, contains(_esc(note!)));

    // 无法量化时显示 `—`，不是「0 / —」。
    expect(
      html,
      contains('<tr><td>${_esc(zh.coverage.dimensions.ios_signature)}</td>'
          '<td>${_esc(zh.coverage.not_applicable)}</td>'),
    );
    expect(html, contains('<td>—</td>'));
    expect(html, isNot(contains('0 / —')));

    // 机器 id 与英文回退都不该出现在正文里。
    expect(html, isNot(contains('<code>ios.infoPlist</code>')));
    expect(html, isNot(contains('<code>ios.assets</code>')));
    expect(html, isNot(contains('<code>ios.signature</code>')));
    expect(html, isNot(contains('RAW-NOTE')));
    expect(html, isNot(contains('<td>covered</td>')));
    expect(html, isNot(contains('<td>partial</td>')));
  });

  test('引擎方法论局限在 HTML 中本地化呈现', () async {
    final zh = await _useLocale('zh-CN');
    const note = AnalysisNote('ios.offline_static_analysis', 'RAW-OFFLINE');
    final html = AnalysisReport.renderHtml(
      _result(_findings(), limitations: const [note]),
      zh,
      generatedAt: _at,
    );
    final expected = AnalysisReport.limitationNoteText(note, zh);
    expect(expected, isNot('RAW-OFFLINE'));
    expect(html, contains('<h2>${_esc(zh.security.limitations)}</h2>'));
    expect(html, contains('<li>${_esc(expected)}</li>'));
    expect(html, isNot(contains('RAW-OFFLINE')));

    // 没有声明局限时不渲染空小节（空列表会被读成「查了没问题」）。
    final empty = AnalysisReport.renderHtml(
      _result(_findings()),
      zh,
      generatedAt: _at,
    );
    expect(empty, isNot(contains('<h2>${_esc(zh.security.limitations)}</h2>')));
  });

  test('本地化文本与回退文本都仍然转义', () async {
    final zh = await _useLocale('zh-CN');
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

  test('证据来源 / 网络线索类型 / 解码方式本地化，JSON 仍保留机器名', () async {
    final zh = await _useLocale('zh-CN');
    final finding = _finding(
      ruleId: 'IOS-RULE-E',
      evidence: const [
        SecurityEvidence(
          source: SecurityEvidenceSource.dexString,
          location: 'classes.dex',
          detail: 'api.example.com',
        ),
      ],
    );
    final result = _result([finding]);
    final html = AnalysisReport.renderHtml(result, zh, generatedAt: _at);
    final md = AnalysisReport.render(result, zh, generatedAt: _at);
    final json = AnalysisReport.renderJson(result, generatedAt: _at, t: zh);

    final source = zh.security.evidence_sources.dex_string;
    expect(source, isNot('dexString'));
    expect(html, contains('<code>${_esc(source)}</code>'));
    expect(html, isNot(contains('<code>dexString</code>')));
    expect(md, contains(source));
    expect(md, isNot(contains('dexString')));

    // 夹具里的线索类型是 domain、解码方式是 base64。
    final domain = zh.security.network_clue_types.domain;
    final base64 = zh.security.network_decode_encodings.base64;
    expect(domain, isNot('domain'));
    expect(html, contains('<span class="tag">${_esc(domain)}</span>'));
    expect(html, contains('<td>${_esc(base64)}</td>'));
    expect(html, isNot(contains('<span class="tag">domain</span>')));
    expect(html, isNot(contains('<td>base64</td>')));
    expect(md, contains('— $base64'));
    expect(md, isNot(contains('— base64')));

    // JSON 契约保持机器名（程序按枚举名读）。
    final decoded = jsonDecode(json) as Map<String, dynamic>;
    final findingJson = (decoded['findings'] as List).first as Map;
    final evidenceJson = (findingJson['evidence'] as List).first as Map;
    expect(evidenceJson['source'], 'dexString');
    expect(evidenceJson.containsKey('sourceLocalized'), isFalse);
    final networkJson = decoded['network'] as Map;
    final clue = (networkJson['clues'] as List).first as Map;
    expect(clue['type'], 'domain');
    expect(clue.containsKey('typeLocalized'), isFalse);
    final derived = (networkJson['derivedClues'] as List).first as Map;
    expect(derived['type'], 'domain');
    expect(derived['encoding'], 'base64');
    expect(derived.containsKey('typeLocalized'), isFalse);
    expect(derived.containsKey('encodingLocalized'), isFalse);

    // 英文界面同样是文案（DEX strings / Domain / Base64），不是枚举名。
    final en = await _useLocale('en');
    final enHtml = AnalysisReport.renderHtml(result, en, generatedAt: _at);
    expect(
      enHtml,
      contains('<code>${_esc(en.security.evidence_sources.dex_string)}</code>'),
    );
    expect(
      enHtml,
      contains(
        '<span class="tag">${_esc(en.security.network_clue_types.domain)}</span>',
      ),
    );
    expect(
      enHtml,
      contains('<td>${_esc(en.security.network_decode_encodings.base64)}</td>'),
    );
    expect(enHtml, isNot(contains('<code>dexString</code>')));
  });

  test('头部平台与标题回退本地化：不把枚举名或硬编码英文印进报告', () async {
    final zh = await _useLocale('zh-CN');
    final html = AnalysisReport.renderHtml(
      _result(_findings()),
      zh,
      generatedAt: _at,
    );
    // 夹具平台是 ios：头部应显示 iOS，不是枚举名 ios。
    expect(html, contains(' · ${zh.file_info.platform_ios}<br>'));
    expect(html, isNot(contains(' · ios<br>')));

    // 无应用名、无文件名时 <title> 用本地化的报告标题，不是硬编码英文。
    final bare = HtmlReport.render(const {}, zh);
    expect(bare, contains('<title>${_esc(zh.html_report.title)}</title>'));
    expect(bare, isNot(contains('AppInfoTool Report')));
    await _useLocale('en');
  });

  test('加固包：HTML 在统计下方挂范围提示，普通包不挂', () async {
    final zh = await _useLocale('zh-CN');
    final packer = _finding(
      ruleId: 'ANDROID-PACKER',
      platform: SecurityPlatform.android,
      category: SecurityCategory.other,
      severity: SecuritySeverity.info,
      confidence: SecurityConfidence.suspected,
      messageCode: 'android.packer',
      messageArgs: {
        'names': ['360加固'],
      },
      finding: 'RAW-PACKER',
      recommendation: 'RAW-PACKER-REC',
    );
    PackageAnalysisResult androidWith(List<SecurityFinding> findings) =>
        PackageAnalysisResult(
          platform: PackagePlatform.android,
          fileName: const FieldValue<String>.extracted(
            'x.apk',
            source: FieldSource.fileSystem,
          ),
          fileSize: const FieldValue<int>.extracted(
            1,
            source: FieldSource.fileSystem,
          ),
          security: SecurityAnalysisResult(
            engineVersion: 'e',
            rulesVersion: 'r',
            findings: findings,
          ),
        );

    final html = AnalysisReport.renderHtml(
      androidWith([packer]),
      zh,
      generatedAt: _at,
    );
    final banner = AnalysisReport.hardeningBanner([packer], zh)!;
    expect(
      html,
      contains('<div class="callout"><strong>'
          '${_esc(zh.security.packer_banner_title)}</strong>'
          '${_esc(banner.body)}</div>'),
    );
    expect(banner.body, contains('360加固'));
    expect(html, isNot(contains('{names}')));
    // 横幅在发现项与能力概览之前。
    expect(
      html.indexOf('class="callout"'),
      lessThan(html.indexOf('<h2>${_esc(zh.html_report.findings)}</h2>')),
    );

    // 普通包不挂横幅（不制造假警告）。
    final plain = AnalysisReport.renderHtml(
      androidWith(const []),
      zh,
      generatedAt: _at,
    );
    expect(plain, isNot(contains('class="callout"')));

    // 英文界面同样是文案（引号被转义）。
    final en = await _useLocale('en');
    final enHtml = AnalysisReport.renderHtml(
      androidWith([packer]),
      en,
      generatedAt: _at,
    );
    expect(
      enHtml,
      contains('<strong>${_esc(en.security.packer_banner_title)}</strong>'),
    );
    expect(enHtml, contains(_esc('360加固')));
    await _useLocale('en');
  });
}
