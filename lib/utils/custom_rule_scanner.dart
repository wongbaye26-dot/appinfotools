import 'dart:convert';
import 'dart:typed_data';

import 'package:analysis_model/analysis_model.dart';
import 'package:archive/archive.dart' show ArchiveFile;
import 'package:apk_parser/apk_parser.dart';

/// 一次自定义规则扫描的结果。
class CustomRuleScanResult {
  final List<SecurityFinding> findings;
  final int matchedRules;

  /// 被跳过的规则（正则写错、目标不支持等），用于把「没跑」说清楚。
  final List<String> skippedRules;

  final bool truncated;

  const CustomRuleScanResult({
    this.findings = const [],
    this.matchedRules = 0,
    this.skippedRules = const [],
    this.truncated = false,
  });
}

/// 执行用户自定义规则。
///
/// 与内置规则一样产出 [SecurityFinding]，`ruleId` 为 `CUSTOM-<id>`，
/// 便于与内置规则区分。规则只在**用户配置了**的时候跑，默认零开销。
class CustomRuleScanner {
  CustomRuleScanner._();

  /// 一次扫描最多读取的文本条目数。
  static const int maxTextEntries = 200;

  /// 单个文本条目最多读的字节数。
  static const int maxBytesPerEntry = 512 * 1024;

  /// 文本读取总量上限，防止一个几十万文件的包把内存吃光。
  static const int maxTotalTextBytes = 8 * 1024 * 1024;

  /// 一条规则最多保留的证据条数。
  static const int maxEvidencePerRule = 10;

  /// 扫描整个包的条目名与文本内容。
  ///
  /// [permissions] 由调用方传入（解析阶段已经拿到清单），避免重复读 XML。
  static Future<CustomRuleScanResult> scan(
    String apkPath, {
    required List<CustomRule> rules,
    List<String> permissions = const [],
  }) async {
    final enabled = rules.where((rule) => rule.enabled).toList();
    if (enabled.isEmpty) return const CustomRuleScanResult();

    final valid = <CustomRule>[];
    final skipped = <String>[];
    for (final rule in enabled) {
      try {
        rule.validate();
        valid.add(rule);
      } on CustomRuleException catch (e) {
        skipped.add(e.message);
      }
    }
    if (valid.isEmpty) {
      return CustomRuleScanResult(skippedRules: skipped);
    }

    final reader = ApkReader();
    final open = await reader.open(apkPath);
    if (!open.isOk) {
      reader.close();
      return CustomRuleScanResult(
        skippedRules: [...skipped, '无法打开安装包：${open.description}'],
      );
    }

    final findings = <SecurityFinding>[];
    var matched = 0;
    var truncated = false;
    try {
      final entryNames = reader.listFiles();
      final textEntries = <String>[];
      var textBytes = 0;
      for (final file in reader.archive?.files ?? const <ArchiveFile>[]) {
        if (!file.isFile) continue;
        if (textEntries.length >= maxTextEntries) {
          truncated = true;
          break;
        }
        if (file.size > maxBytesPerEntry) continue;
        if (textBytes + file.size > maxTotalTextBytes) {
          truncated = true;
          break;
        }
        textEntries.add(file.name);
        textBytes += file.size;
      }

      for (final rule in valid) {
        final evidence = <SecurityEvidence>[];
        var hits = 0;
        switch (rule.kind) {
          case CustomRuleKind.permission:
            for (final permission in permissions) {
              if (permission == rule.pattern ||
                  permission.endsWith('.${rule.pattern}')) {
                hits++;
                if (evidence.length < maxEvidencePerRule) {
                  evidence.add(
                    SecurityEvidence(
                      source: SecurityEvidenceSource.manifest,
                      location: 'AndroidManifest.xml / uses-permission',
                      detail: permission,
                    ),
                  );
                }
              }
            }
          case CustomRuleKind.nativeLibrary:
            final pattern = _globPattern(rule.pattern);
            for (final name in entryNames) {
              if (!name.endsWith('.so')) continue;
              if (!pattern.hasMatch(name)) continue;
              hits++;
              if (evidence.length < maxEvidencePerRule) {
                evidence.add(
                  SecurityEvidence(
                    source: SecurityEvidenceSource.nativeSymbol,
                    location: name,
                    detail: name,
                  ),
                );
              }
            }
          case CustomRuleKind.filePath:
            final pattern = _globPattern(rule.pattern);
            for (final name in entryNames) {
              if (!pattern.hasMatch(name)) continue;
              hits++;
              if (evidence.length < maxEvidencePerRule) {
                evidence.add(
                  SecurityEvidence(
                    source: SecurityEvidenceSource.other,
                    location: name,
                    detail: name,
                  ),
                );
              }
            }
          case CustomRuleKind.textContent:
            final regex = RegExp(rule.pattern, caseSensitive: false);
            for (final name in textEntries) {
              final bytes = reader.readFile(name);
              if (bytes == null) continue;
              final text = _decodeText(bytes);
              if (text == null) continue;
              for (final match in regex.allMatches(text)) {
                hits++;
                if (evidence.length >= maxEvidencePerRule) break;
                evidence.add(
                  SecurityEvidence(
                    source: SecurityEvidenceSource.other,
                    location: name,
                    detail: _snippet(text, match.start, match.end),
                  ),
                );
              }
              if (hits >= maxEvidencePerRule * 10) break;
            }
        }
        if (evidence.isEmpty) continue;
        matched++;
        findings.add(
          SecurityFinding(
            ruleId: rule.findingRuleId,
            platform: SecurityPlatform.android,
            category: rule.category,
            severity: rule.severity,
            confidence: SecurityConfidence.independentCapability,
            finding: rule.description.isNotEmpty
                ? '${rule.name}：${rule.description}'
                : rule.name,
            evidence: evidence,
            recommendation: '按团队约定核对这条命中项；自定义规则由使用者维护，'
                '不随应用更新自动调整。',
          ),
        );
      }
    } finally {
      reader.close();
    }

    return CustomRuleScanResult(
      findings: findings,
      matchedRules: matched,
      skippedRules: skipped,
      truncated: truncated,
    );
  }

  /// glob → 正则：`*` 匹配任意字符（含 `/`），`?` 匹配单字符。
  static RegExp _globPattern(String glob) {
    final buffer = StringBuffer('^');
    for (var i = 0; i < glob.length; i++) {
      final char = glob[i];
      switch (char) {
        case '*':
          buffer.write('.*');
        case '?':
          buffer.write('.');
          break;
        default:
          buffer.write(RegExp.escape(char));
      }
    }
    buffer.write(r'$');
    return RegExp(buffer.toString(), caseSensitive: false);
  }

  static String? _decodeText(Uint8List bytes) {
    try {
      return utf8.decode(bytes, allowMalformed: false);
    } on FormatException {
      // 二进制条目（图片、DEX）不是文本，跳过而不是硬转成乱码再匹配。
      return null;
    }
  }

  static String _snippet(String text, int start, int end) {
    final left = (start - 40).clamp(0, text.length);
    final right = (end + 40).clamp(0, text.length);
    final snippet = text.substring(left, right).replaceAll(
          RegExp(r'\s+'),
          ' ',
        );
    return snippet.length <= 160 ? snippet : '${snippet.substring(0, 160)}…';
  }
}
