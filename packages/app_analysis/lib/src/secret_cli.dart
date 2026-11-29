// CLI 的敏感信息扫描（V3 F01 / F09 补齐）。
//
// 与 GUI 的差别只在「入口」：规则、脱敏、指纹都复用 `analysis_model` 的
// SecretScanner，输出也只写脱敏值 —— 明文永不进入 CLI 结果。
//
// 只扫文本类条目：二进制（图片、so、dex）用正则匹配会产生大量无意义命中，
// GUI 侧对 DEX 走的是字符串表专用路径，CLI v1 先不做。

import 'dart:convert';

import 'package:analysis_model/analysis_model.dart';
import 'package:archive/archive.dart';

/// 扫描预算：CLI 不应该因为一个 2 GB 的包卡住或被内存打爆。
class SecretCliLimits {
  const SecretCliLimits();

  static const int maxEntries = 200;
  static const int maxEntryBytes = 512 * 1024;
  static const int maxTotalBytes = 8 * 1024 * 1024;
}

class SecretCli {
  SecretCli._();

  static const Set<String> _textExtensions = {
    '.json',
    '.xml',
    '.txt',
    '.properties',
    '.yml',
    '.yaml',
    '.ini',
    '.cfg',
    '.conf',
    '.env',
    '.js',
    '.html',
    '.htm',
    '.pem',
    '.plist',
    '.gradle',
  };

  /// 只看扩展名：大小预算另算，否则「太大而跳过」会被混进「不是文本」。
  static bool isTextPath(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('/')) return false;
    final dot = lower.lastIndexOf('.');
    if (dot < 0) return false;
    return _textExtensions.contains(lower.substring(dot));
  }

  static bool isScannable(String path, int size) =>
      size > 0 && size <= SecretCliLimits.maxEntryBytes && isTextPath(path);

  /// 扫描归档里的文本条目，返回报告分节（Map 可直接进 JSON）。
  static Map<String, dynamic> scanArchive(Archive archive) {
    final matches = <SecretMatch>[];
    var scanned = 0;
    var totalBytes = 0;
    var skippedByBudget = 0;

    for (final entry in archive.files) {
      if (!entry.isFile) continue;
      final size = entry.size;
      if (!isTextPath(entry.name)) continue;
      if (size <= 0 || size > SecretCliLimits.maxEntryBytes) {
        skippedByBudget++;
        continue;
      }
      if (scanned >= SecretCliLimits.maxEntries ||
          totalBytes + size > SecretCliLimits.maxTotalBytes) {
        skippedByBudget++;
        continue;
      }
      final text = utf8.decode(
        entry.content as List<int>,
        allowMalformed: true,
      );
      final outcome = SecretScanner.scanText(text, location: entry.name);
      matches.addAll(outcome.matches);
      scanned++;
      totalBytes += size;
    }

    matches.sort((a, b) => a.location.compareTo(b.location));
    return {
      'scanner': SecretScanner.extractorId,
      'scannedEntries': scanned,
      'scannedBytes': totalBytes,
      'skippedByBudget': skippedByBudget,
      'matchCount': matches.length,
      'matches': [for (final match in matches) match.toJson()],
      'limitation': '只扫文本类条目；命中是正则启发式，需人工确认。',
    };
  }
}
