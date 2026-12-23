// 「疑似」级安全发现的**验证路径**。
//
// ## 为什么需要
//
// `suspected` 的语义是「线索同现，但静态分析没证实数据真的流过去」。
// 此前所有 suspected 发现都在建议末尾追加同一句通用提示
// （`verify_suspected_hint`），用户读完仍然不知道「到底怎么核」。
// 本文件钉住三件事：
// 1. 只有 `suspected` 才有验证路径 —— `confirmed` 是已证实的事实，
//    `independentCapability` 只陈述能力，都不该给出「怎么验」；
// 2. 按规则语义分组：数据外发 / 权限流程 / 加固 / WebView 各有对应步骤，
//    未分组的 suspected 规则按平台回退到通用步骤；
// 3. 验证路径在 Markdown 报告与卡片展开区都真的显示出来，且卡片里可单独复制；
//    建议文本本身不再被追加旧提示。

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/models/analysis/package_analysis_result.dart';
import 'package:apk_info_tool/utils/analysis_report.dart';
import 'package:apk_info_tool/widgets/copy_icon_button.dart';
import 'package:apk_info_tool/widgets/security_finding_card.dart';
import 'package:apk_parser/apk_parser.dart'
    show AndroidComponent, ComponentType, ContainerStructure;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final DateTime _at = DateTime.utc(2026, 12, 21, 12, 0, 0);

SecurityFinding _finding({
  required String ruleId,
  SecurityPlatform platform = SecurityPlatform.android,
  SecurityConfidence confidence = SecurityConfidence.suspected,
  String recommendation = '人工核查。',
}) =>
    SecurityFinding(
      ruleId: ruleId,
      platform: platform,
      category: SecurityCategory.dataExfiltration,
      severity: SecuritySeverity.p1,
      confidence: confidence,
      finding: '线索同现。',
      evidence: const [
        SecurityEvidence(
          source: SecurityEvidenceSource.manifest,
          location: 'AndroidManifest.xml',
          detail: 'detail',
        ),
      ],
      recommendation: recommendation,
    );

PackageAnalysisResult _android(SecurityAnalysisResult security) =>
    PackageAnalysisResult(
      platform: PackagePlatform.android,
      fileName: const FieldValue<String>.extracted(
        'example.apk',
        source: FieldSource.fileSystem,
      ),
      fileSize: const FieldValue<int>.extracted(
        123456,
        source: FieldSource.fileSystem,
      ),
      sha256: const FieldValue<String>.extracted(
        'abc123',
        source: FieldSource.fileSystem,
      ),
      appName: const FieldValue<String>.extracted(
        'Example',
        source: FieldSource.builtinParser,
      ),
      packageId: const FieldValue<String>.extracted(
        'com.example.app',
        source: FieldSource.builtinParser,
      ),
      version: const FieldValue<String>.extracted(
        '1.2.3',
        source: FieldSource.builtinParser,
      ),
      buildNumber: const FieldValue<String>.absent(
        source: FieldSource.builtinParser,
      ),
      signatureVerdict: PackageAnalysisResult.verdictFrom(null),
      android: AndroidPackageInfo(
        minSdkVersion: const FieldValue<int>.extracted(
          21,
          source: FieldSource.builtinParser,
        ),
        maxSdkVersion: const FieldValue<int>.absent(
          source: FieldSource.builtinParser,
        ),
        debuggable: const FieldValue<bool>.absent(
          source: FieldSource.builtinParser,
        ),
        permissions: const FieldValue<List<String>>.extracted(
          ['android.permission.INTERNET'],
          source: FieldSource.builtinParser,
        ),
        components: const FieldValue<List<AndroidComponent>>.extracted(
          [
            AndroidComponent(
              type: ComponentType.activity,
              name: 'com.example.app.MainActivity',
              exported: true,
            ),
          ],
          source: FieldSource.builtinParser,
        ),
        structure: const ContainerStructure(fileEntryCount: 12),
      ),
      security: security,
    );

Future<void> _pumpExpanded(WidgetTester tester, SecurityFinding finding) async {
  await tester.pumpWidget(
    TranslationProvider(
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SecurityFindingCard(finding: finding),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text(finding.ruleId));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await LocaleSettings.setLocaleRaw('zh-CN');
  });

  tearDownAll(() async {
    await LocaleSettings.setLocaleRaw('en');
  });

  group('AnalysisReport.verificationText', () {
    test('非 suspected 置信度不给出验证路径', () {
      for (final confidence in [
        SecurityConfidence.confirmed,
        SecurityConfidence.independentCapability,
        SecurityConfidence.unknown,
      ]) {
        final finding = _finding(
          ruleId: 'ANDROID-RULE-C',
          confidence: confidence,
        );
        expect(
          AnalysisReport.verificationText(finding, t),
          isNull,
          reason: '$confidence 不该有「怎么验」',
        );
      }
    });

    test('按规则语义分组返回对应文案', () {
      final v = t.security.verify;
      final cases = <String, (SecurityPlatform, String)>{
        for (final id in [
          'ANDROID-RULE-A',
          'ANDROID-RULE-B',
          'ANDROID-RULE-C',
          'ANDROID-RULE-E',
          'ANDROID-RULE-G',
        ])
          id: (SecurityPlatform.android, v.android_exfil),
        for (final id in [
          'IOS-RULE-B',
          'IOS-RULE-C',
          'IOS-RULE-E',
          'IOS-RULE-G',
          'IOS-RULE-G-COMMON',
        ])
          id: (SecurityPlatform.ios, v.ios_exfil),
        for (final id in [
          'IOS-RULE-A',
          'IOS-PHOTO-PICKER',
          'IOS-PHOTO-LIBRARY',
          'IOS-PHOTO-LIBRARY-NO-USAGE',
          'IOS-CAMERA',
          'IOS-CAMERA-NO-USAGE',
          'IOS-USAGE-MISSING-FOR-API',
        ])
          id: (SecurityPlatform.ios, v.ios_permission),
        'ANDROID-PERMISSION-WITHOUT-API': (
          SecurityPlatform.android,
          v.android_permission
        ),
        'ANDROID-PACKER': (SecurityPlatform.android, v.android_packer),
        'ANDROID-WEBVIEW-BRIDGE': (SecurityPlatform.android, v.android_webview),
      };
      for (final entry in cases.entries) {
        final (platform, expected) = entry.value;
        final finding = _finding(ruleId: entry.key, platform: platform);
        final actual = AnalysisReport.verificationText(finding, t);
        expect(actual, expected, reason: '${entry.key} 分组不对');
        expect(actual, isNotEmpty);
      }
    });

    test('未分组的 suspected 规则按平台回退到通用步骤', () {
      final android = _finding(ruleId: 'ANDROID-RULE-UNKNOWN');
      final ios = _finding(
        ruleId: 'IOS-RULE-UNKNOWN',
        platform: SecurityPlatform.ios,
      );
      expect(
        AnalysisReport.verificationText(android, t),
        t.security.verify.android_generic,
      );
      expect(
        AnalysisReport.verificationText(ios, t),
        t.security.verify.ios_generic,
      );
    });

    test('建议文本不再被追加通用提示', () {
      final finding = _finding(ruleId: 'ANDROID-RULE-C');
      expect(AnalysisReport.recommendationText(finding, t), '人工核查。');
    });
  });

  group('验证路径进入报告与卡片', () {
    test('Markdown 对 suspected 输出验证路径行，对 confirmed 不输出', () {
      final suspected = SecurityAnalysisResult(
        engineVersion: 'e',
        rulesVersion: 'r',
        findings: [_finding(ruleId: 'ANDROID-RULE-C')],
      );
      final md = AnalysisReport.render(
        _android(suspected),
        t,
        generatedAt: _at,
      );
      expect(
        md,
        contains(
            '- **${t.security.verify.title}:** ${t.security.verify.android_exfil}'),
      );

      final confirmed = SecurityAnalysisResult(
        engineVersion: 'e',
        rulesVersion: 'r',
        findings: [
          _finding(
            ruleId: 'ANDROID-RULE-C',
            confidence: SecurityConfidence.confirmed,
          ),
        ],
      );
      final mdConfirmed = AnalysisReport.render(
        _android(confirmed),
        t,
        generatedAt: _at,
      );
      expect(
        mdConfirmed,
        isNot(contains(t.security.verify.title)),
        reason: 'confirmed 发现不该出现验证路径',
      );
    });

    testWidgets('卡片展开显示验证路径且可单独复制', (tester) async {
      final finding = _finding(ruleId: 'ANDROID-RULE-C');
      await _pumpExpanded(tester, finding);

      final expected = t.security.verify.android_exfil;
      expect(find.text(t.security.verify.title), findsOneWidget);
      expect(find.text(expected), findsOneWidget);
      // 中文界面下不能出现英文回退文案。
      expect(find.text(t.security.verify.android_generic), findsNothing);

      final copied = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(() =>
          messenger.setMockMethodCallHandler(SystemChannels.platform, null));

      final button = find.byWidgetPredicate(
        (w) => w is CopyIconButton && w.text == expected,
      );
      expect(button, findsOneWidget);
      await tester.tap(button);
      await tester.pump();
      expect(copied, contains(expected));
    });

    testWidgets('confirmed 发现展开后不显示验证路径区块', (tester) async {
      await _pumpExpanded(
        tester,
        _finding(
          ruleId: 'ANDROID-RULE-C',
          confidence: SecurityConfidence.confirmed,
        ),
      );
      expect(find.text(t.security.verify.title), findsNothing);
    });
  });
}
