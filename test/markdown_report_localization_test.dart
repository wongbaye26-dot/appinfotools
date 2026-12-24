// Markdown 报告的呈现层文案。
//
// 与 HTML 报告同一类问题：引擎/JSON 里的机器名（`p1` / `suspected` /
// `privateKey`）此前原样印进 Markdown —— 中文报告里混着机器名，
// 同一份发现导出成 Markdown 与 HTML 读起来对不上；盗 U 等级用的是模型上的
// 英文 `label`，而不是界面同一份本地化文案。
// 本文件钉住：
// 1. 发现项标题与结论段用 `P1` / `INFO`（不是 `p1` / `info`），置信度走 i18n；
// 2. 盗 U 等级与界面同一份文案（`DetailRenderer.cryptoTheftLevelLabel`）；
// 3. 敏感信息表格的列标题与类型走 i18n（不是 `kind.name`）；
// 4. JSON 契约不变：仍然输出机器名（`p1` / `suspected` / `privateKey`）。

import 'dart:convert';

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/models/analysis/package_analysis_result.dart';
import 'package:apk_info_tool/utils/analysis_report.dart';
import 'package:apk_info_tool/utils/report_extras.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ipa_parser/ipa_parser.dart';

final DateTime _at = DateTime.utc(2026, 12, 24, 12, 0, 0);

/// 语言包是 deferred（懒加载）的：必须 await `setLocaleRaw` 再取 `t`。
Future<Translations> _useLocale(String raw) async {
  await LocaleSettings.setLocaleRaw(raw);
  return t;
}

SecurityFinding _finding() => const SecurityFinding(
      ruleId: 'IOS-RULE-C',
      platform: SecurityPlatform.ios,
      category: SecurityCategory.dataExfiltration,
      severity: SecuritySeverity.p1,
      confidence: SecurityConfidence.suspected,
      finding: 'RAW-FINDING',
      evidence: [],
      recommendation: 'RAW-RECOMMENDATION',
      messageCode: 'ios.rule_c',
      recommendationCode: 'ios.rule_c.manual_review',
    );

CryptoTheftAssessment _theft() => CryptoTheftAssessment(
      id: 'ios.crypto.theft',
      level: CryptoTheftLevel.suspicious,
      primaryTechnique: TheftTechnique.addressSwap,
      chain: const [
        TechniqueEvidence(
          technique: TheftTechnique.addressSwap,
          stage: ChainStage.capability,
          signalId: 'capability',
          strength: TechniqueStrength.stringOnly,
          supported: true,
          ruleIds: ['IOS-RULE-C'],
        ),
        TechniqueEvidence(
          technique: TheftTechnique.addressSwap,
          stage: ChainStage.source,
          signalId: 'source',
          strength: TechniqueStrength.stringOnly,
          supported: true,
        ),
        TechniqueEvidence(
          technique: TheftTechnique.addressSwap,
          stage: ChainStage.injection,
          signalId: 'injection',
          strength: TechniqueStrength.stringOnly,
          supported: false,
        ),
        TechniqueEvidence(
          technique: TheftTechnique.addressSwap,
          stage: ChainStage.payload,
          signalId: 'payload',
          strength: TechniqueStrength.stringOnly,
          supported: false,
        ),
        TechniqueEvidence(
          technique: TheftTechnique.addressSwap,
          stage: ChainStage.family,
          signalId: 'family',
          strength: TechniqueStrength.stringOnly,
          supported: false,
        ),
      ],
      missing: const [],
      confidence: SecurityConfidence.suspected,
      severity: SecuritySeverity.p2,
      score: 40,
      scoringVersion: 'v1',
    );

PackageAnalysisResult _result() => PackageAnalysisResult(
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
        findings: [_finding()],
        cryptoTheft: _theft(),
      ),
    );

SecretMatch _secret() => SecretMatch(
      id: 'v1:0123456789abcdef0123456789abcdef',
      ruleId: 'private-key',
      kind: SecretKind.privateKey,
      redactedValue: 'MIIE…AB',
      valueSha256: 'a1b2c3d4e5f60718',
      location: 'assets/key.pem',
      contextRedacted: 'key: "MIIE…AB"',
      confidence: SecretConfidence.high,
      extractorId: SecretScanner.extractorId,
    );

void main() {
  test('中文界面：发现项档位与置信度是呈现层文案，不是机器名', () async {
    final zh = await _useLocale('zh-CN');
    final md = AnalysisReport.render(_result(), zh, generatedAt: _at);

    // 发现项标题与结论段都用 P1，不是 p1。
    expect(md, contains('### IOS-RULE-C [P1]'));
    expect(md, isNot(contains('### IOS-RULE-C [p1]')));
    expect(md, contains('`IOS-RULE-C` [P1] '));
    expect(md, isNot(contains('`IOS-RULE-C` [p1]')));

    // 置信度走 i18n（「疑似」），不是枚举名 suspected。
    expect(
      md,
      contains('- **${zh.report.label_confidence}:** '
          '${zh.security.confidence_suspected}'),
    );
    expect(
        md, isNot(contains('- **${zh.report.label_confidence}:** suspected')));
    await _useLocale('en');
  });

  test('英文界面同样用档位标识与文案（不是枚举名）', () async {
    final en = await _useLocale('en');
    final md = AnalysisReport.render(_result(), en, generatedAt: _at);

    expect(md, contains('### IOS-RULE-C [P1]'));
    expect(md, isNot(contains('### IOS-RULE-C [p1]')));
    expect(
      md,
      contains('- **${en.report.label_confidence}:** '
          '${en.security.confidence_suspected}'),
    );
    expect(
        md, isNot(contains('- **${en.report.label_confidence}:** suspected')));
    expect(en.security.confidence_suspected, 'Suspected');
  });

  test('盗 U 风险：等级与档位走本地化文案，与界面同一份', () async {
    final zh = await _useLocale('zh-CN');
    final zhMd = AnalysisReport.render(_result(), zh, generatedAt: _at);
    expect(
      zhMd,
      contains('${zh.theft.level_suspicious} '
          '(P2/${zh.security.confidence_suspected})'),
    );
    expect(zhMd, isNot(contains('suspicious (p2/suspected)')));

    final en = await _useLocale('en');
    final enMd = AnalysisReport.render(_result(), en, generatedAt: _at);
    expect(
      enMd,
      contains('${en.theft.level_suspicious} '
          '(P2/${en.security.confidence_suspected})'),
    );
    expect(enMd, isNot(contains('suspicious (p2/suspected)')));

    // JSON 仍然是模型字段的机器名，界面/报告的本地化不影响程序读取。
    final decoded = jsonDecode(
      AnalysisReport.renderJson(_result(), generatedAt: _at, t: zh),
    ) as Map<String, dynamic>;
    final security = decoded['security'] as Map<String, dynamic>;
    final theft = security['cryptoTheft'] as Map<String, dynamic>;
    expect(theft['level'], 'suspicious');
    expect(theft['severity'], 'p2');
    expect(theft['confidence'], 'suspected');
    await _useLocale('en');
  });

  test('敏感信息小节：列标题与类型本地化，JSON 仍保留机器名', () async {
    final zh = await _useLocale('zh-CN');
    final extras = ReportExtras(secrets: [_secret()]);
    final md = AnalysisReport.render(
      _result(),
      zh,
      generatedAt: _at,
      extras: extras,
    );

    // 列标题不是把小节标题（`t.secrets.title`）拿来当表头。
    expect(
      md,
      contains('| ${zh.secrets.column_kind_value} | '
          '${zh.secrets.column_location_fingerprint} |'),
    );
    // 类型是「私钥」，不是枚举名 privateKey。
    expect(
      md,
      contains('| ${zh.secrets.kind_private_key} · MIIE…AB'),
    );
    expect(md, isNot(contains('privateKey')));
    expect(zh.secrets.column_kind_value, isNot(zh.secrets.title));

    // JSON 的 secrets 与 findings 仍按枚举名输出（程序契约）。
    final decoded = jsonDecode(
      AnalysisReport.renderJson(
        _result(),
        generatedAt: _at,
        t: zh,
        extras: extras,
      ),
    ) as Map<String, dynamic>;
    final secrets = decoded['secrets'] as List<dynamic>;
    expect((secrets.single as Map)['kind'], 'privateKey');
    final findings = decoded['findings'] as List<dynamic>;
    final finding = findings.single as Map;
    expect(finding['severity'], 'p1');
    expect(finding['confidence'], 'suspected');
    await _useLocale('en');
  });

  test('iOS 图标配置摘要与盗 U 链/基线标签本地化，不混入英文', () async {
    final zh = await _useLocale('zh-CN');
    final result = PackageAnalysisResult(
      platform: PackagePlatform.ios,
      fileName: const FieldValue<String>.extracted(
        'x.ipa',
        source: FieldSource.fileSystem,
      ),
      fileSize: const FieldValue<int>.extracted(
        1,
        source: FieldSource.fileSystem,
      ),
      ios: IosPackageInfo(
        container: const IpaContainer(),
        icons: const FieldValue<IosIconConfiguration>.extracted(
          IosIconConfiguration(
            primary: IosIconSet(iconFiles: ['AppIcon60x60']),
            alternate: {
              'dark': IosIconSet(iconFiles: ['AppIconDark'])
            },
            legacyIconFiles: ['Icon.png'],
          ),
          source: FieldSource.infoPlist,
        ),
      ),
      security: SecurityAnalysisResult(
        engineVersion: 'e',
        rulesVersion: 'r',
        cryptoTheft: _theft(),
        baseline: const BaselineMatch(
          status: BaselineStatus.mismatch,
          entryId: 'official.demo',
          expectedFingerprintPrefixes: ['aa:bb'],
          actualFingerprintPrefixes: ['cc:dd'],
        ),
      ),
    );
    final md = AnalysisReport.render(result, zh, generatedAt: _at);

    // 图标配置摘要复用 ios_info.icon_source_*（与详情页同一份），不是英文原词。
    expect(md, contains(zh.ios_info.icon_source_primary));
    expect(md, contains('${zh.ios_info.icon_source_alternate} ×1'));
    expect(md, contains('${zh.ios_info.icon_source_legacy} ×1'));
    expect(md, isNot(contains('legacy file')));
    expect(md, isNot(contains('1 alternate')));
    expect(md, isNot(contains('1 legacy')));

    // 盗 U 链的规则标签与官方基线的期望/实际标签走 i18n。
    expect(md, contains('- ${zh.theft.rules_label}: IOS-RULE-C'));
    expect(md, isNot(contains('- rules:')));
    expect(md, contains('- ${zh.theft.baseline_expected}: aa:bb'));
    expect(md, contains('- ${zh.theft.baseline_actual}: cc:dd'));
    expect(md, isNot(contains('- expected:')));
    expect(md, isNot(contains('- actual:')));

    // 英文界面同样是文案，不退回机器名或硬编码英文。
    final en = await _useLocale('en');
    final enMd = AnalysisReport.render(result, en, generatedAt: _at);
    expect(enMd, contains(en.ios_info.icon_source_primary));
    expect(enMd, contains('- ${en.theft.rules_label}: IOS-RULE-C'));
    expect(enMd, contains('- ${en.theft.baseline_expected}: aa:bb'));
    expect(enMd, contains('- ${en.theft.baseline_actual}: cc:dd'));
    await _useLocale('en');
  });

  test('加固包：安全章节最前面给出范围提示，JSON 渲染副本同步挂横幅', () async {
    final zh = await _useLocale('zh-CN');
    const packer = SecurityFinding(
      ruleId: 'ANDROID-PACKER',
      platform: SecurityPlatform.android,
      category: SecurityCategory.other,
      severity: SecuritySeverity.info,
      confidence: SecurityConfidence.suspected,
      finding: 'RAW-PACKER',
      evidence: [],
      recommendation: 'RAW-PACKER-REC',
      messageCode: 'android.packer',
      messageArgs: {
        'names': ['360加固'],
      },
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

    final result = androidWith([packer]);
    final md = AnalysisReport.render(result, zh, generatedAt: _at);
    final banner = AnalysisReport.hardeningBanner([packer], zh);
    expect(banner, isNotNull);
    expect(banner!.title, zh.security.packer_banner_title);
    expect(banner.body, contains('360加固'));
    expect(banner.body, isNot(contains('{names}')));

    // 横幅是引用块，排在安全章节标题之后、第一条发现之前。
    expect(md, contains('> **${zh.security.packer_banner_title}**'));
    expect(md, contains('> ${banner.body}'));
    final headingAt = md.indexOf('## ${zh.security.title}');
    final bannerAt = md.indexOf(zh.security.packer_banner_title);
    final findingAt = md.indexOf('### ANDROID-PACKER');
    expect(headingAt, isNonNegative);
    expect(bannerAt, greaterThan(headingAt));
    expect(findingAt, greaterThan(bannerAt));

    // JSON 渲染副本挂本地化横幅（供 HTML），发现项本身仍按契约输出。
    final decoded = jsonDecode(
      AnalysisReport.renderJson(result, generatedAt: _at, t: zh),
    ) as Map<String, dynamic>;
    final jsonBanner = decoded['hardeningBannerLocalized'] as Map?;
    expect(jsonBanner, isNotNull);
    expect(jsonBanner!['title'], zh.security.packer_banner_title);
    expect(jsonBanner['body'], contains('360加固'));

    // 没有加固包时不出现横幅字段，也不挂横幅。
    final plain = androidWith(const []);
    final plainJson = jsonDecode(
      AnalysisReport.renderJson(plain, generatedAt: _at, t: zh),
    ) as Map<String, dynamic>;
    expect(plainJson.containsKey('hardeningBannerLocalized'), isFalse);
    expect(AnalysisReport.hardeningBanner(const [], zh), isNull);
    expect(
      AnalysisReport.render(plain, zh, generatedAt: _at),
      isNot(contains(zh.security.packer_banner_title)),
    );

    // 英文界面同样给文案（不是硬编码中文）。
    final en = await _useLocale('en');
    final enMd = AnalysisReport.render(result, en, generatedAt: _at);
    expect(enMd, contains(en.security.packer_banner_title));
    expect(enMd, contains('360加固'));
    await _useLocale('en');
  });
}
