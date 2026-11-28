import 'dart:convert';
import 'dart:io';

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/utils/custom_rule_scanner.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

/// 造一个最小 APK：只有清单与几个条目，够 scanner 匹配。
File _buildPackage(Directory dir) {
  final archive = Archive()
    ..addFile(ArchiveFile.string('AndroidManifest.xml', '<manifest/>'))
    ..addFile(ArchiveFile.string('assets/config.txt', 'SECRET_TOKEN=abc123\n'))
    ..addFile(
        ArchiveFile.string('res/raw/notice.html', 'visit http://example.com'))
    ..addFile(
        ArchiveFile('lib/arm64-v8a/libcrypto_custom.so', 4, [1, 2, 3, 4]));
  final file = File('${dir.path}/custom.apk');
  file.writeAsBytesSync(ZipEncoder().encode(archive));
  return file;
}

void main() {
  test('文本正则命中并生成 CUSTOM- 规则发现', () async {
    final dir = await Directory.systemTemp.createTemp('custom-rule-');
    addTearDown(() => dir.delete(recursive: true));
    final file = _buildPackage(dir);

    final result = await CustomRuleScanner.scan(
      file.path,
      rules: const [
        CustomRule(
          id: 'secret-token',
          name: '疑似硬编码令牌',
          kind: CustomRuleKind.textContent,
          pattern: r'SECRET_TOKEN=\w+',
          severity: SecuritySeverity.p1,
          category: SecurityCategory.configuration,
        ),
      ],
    );
    expect(result.findings, hasLength(1));
    final finding = result.findings.single;
    expect(finding.ruleId, 'CUSTOM-secret-token');
    expect(finding.severity, SecuritySeverity.p1);
    expect(finding.evidence.single.location, 'assets/config.txt');
    expect(finding.evidence.single.detail, contains('SECRET_TOKEN=abc123'));
    expect(result.matchedRules, 1);
  });

  test('文件 glob、原生库 glob 与权限都按预期匹配', () async {
    final dir = await Directory.systemTemp.createTemp('custom-rule-');
    addTearDown(() => dir.delete(recursive: true));
    final file = _buildPackage(dir);

    final result = await CustomRuleScanner.scan(
      file.path,
      permissions: const ['android.permission.INTERNET'],
      rules: const [
        CustomRule(
          id: 'html-asset',
          name: 'HTML 资源',
          kind: CustomRuleKind.filePath,
          pattern: 'res/raw/*.html',
        ),
        CustomRule(
          id: 'custom-so',
          name: '第三方原生库',
          kind: CustomRuleKind.nativeLibrary,
          pattern: 'lib/*/libcrypto_custom.so',
        ),
        CustomRule(
          id: 'internet',
          name: '联网权限',
          kind: CustomRuleKind.permission,
          pattern: 'INTERNET',
        ),
      ],
    );
    expect(
        result.findings.map((f) => f.ruleId),
        containsAll([
          'CUSTOM-html-asset',
          'CUSTOM-custom-so',
          'CUSTOM-internet',
        ]));
  });

  test('禁用的规则不跑，坏正则会进 skippedRules', () async {
    final dir = await Directory.systemTemp.createTemp('custom-rule-');
    addTearDown(() => dir.delete(recursive: true));
    final file = _buildPackage(dir);

    final result = await CustomRuleScanner.scan(
      file.path,
      rules: const [
        CustomRule(
          id: 'off',
          name: '禁用',
          kind: CustomRuleKind.filePath,
          pattern: '*',
          enabled: false,
        ),
        CustomRule(
          id: 'bad',
          name: '坏正则',
          kind: CustomRuleKind.textContent,
          pattern: '([',
        ),
      ],
    );
    expect(result.findings, isEmpty);
    expect(result.skippedRules, hasLength(1));
    expect(
        utf8.decode(utf8.encode(result.skippedRules.single)), contains('正则'));
  });
}
