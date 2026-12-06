import 'dart:io';

import 'package:apk_parser/apk_parser.dart';
import 'package:flutter/foundation.dart';

import 'package:apk_info_tool/utils/libchecker_data.dart';

/// 库识别扫描的共享入口。
///
/// 库识别 Tab 与 SBOM Tab 都要「读 DEX → 扫类 → 匹配规则」，但两者各自
/// 打开一次 APK、各解压一遍 DEX（20 MB 级别的包约 150 ms）。同一个文件
/// 在切 Tab 时重复扫描，用户看到的是「打开库识别要等一下，切到 SBOM
/// 又等一次」。
///
/// 这里用一个按「路径 + 大小 + 修改时间」索引的进程内缓存收口：同一份
/// 文件在任意面板里只扫一次。缓存只保留最近 8 份，避免连着打开几十个包
/// 后把报告一直攥在内存里。
class LibraryScanService {
  LibraryScanService._();

  static const int maxTotalDexBytes = 96 * 1024 * 1024;

  static final Map<String, Future<LibraryReport>> _cache = {};

  /// 实际执行扫描的次数（测试用：验证缓存命中时不重扫）。
  @visibleForTesting
  static int scanCount = 0;

  /// 打开并扫描；命中缓存时直接返回同一个 Future。
  static Future<LibraryReport> load({
    required String apkPath,
    required String? packageName,
    required List<AndroidComponent> components,
    required ContainerStructure structure,
  }) {
    final key = _keyOf(apkPath);
    return _cache.putIfAbsent(key, () async {
      final report = await _scan(
        apkPath: apkPath,
        packageName: packageName,
        components: components,
        structure: structure,
      );
      return report;
    }).whenComplete(() {
      // 只保留最近 8 份：报告本身不大，但用户可能连着打开几十个包。
      while (_cache.length > 8) {
        _cache.remove(_cache.keys.first);
      }
    });
  }

  static Future<LibraryReport> _scan({
    required String apkPath,
    required String? packageName,
    required List<AndroidComponent> components,
    required ContainerStructure structure,
  }) async {
    scanCount++;
    final rules = await LibCheckerData.ensureLoaded();
    // 图标表与规则分开加载：读不到图标只影响观感，不影响识别结论。
    await LibCheckerData.ensureIconsLoaded();
    final reader = ApkReader();
    try {
      final opened = await reader.open(apkPath);
      if (!opened.isOk) {
        throw StateError('open failed: ${opened.description}');
      }
      final entryNames = reader.listFiles();
      final dexPattern = RegExp(r'^classes\d*\.dex$');
      var signals = DexLibrarySignals.empty;
      var scannedBytes = 0;
      // 总量上限：DEX 扫的是类定义表。超限后停止扫描并标记 truncated ——
      // 结论宁可不全，也不能把界面卡死。
      for (final name in entryNames.where(dexPattern.hasMatch)) {
        final bytes = reader.readFile(name);
        if (bytes == null) continue;
        if (scannedBytes + bytes.length > maxTotalDexBytes) {
          signals = signals.merge(DexLibrarySignals.truncatedMarker);
          break;
        }
        scannedBytes += bytes.length;
        signals = signals.merge(DexLibraryScanner.scan(bytes));
      }
      return LibraryDetector.detect(
        rules: rules,
        packageName: packageName ?? '',
        nativeLibraries: structure.nativeLibraries,
        components: components,
        dex: signals,
        archiveEntries: entryNames.toSet(),
      );
    } finally {
      reader.close();
    }
  }

  /// 文件大小 + 修改时间。取不到 stat 时退回路径本身（宁可多扫一次，
  /// 也不要因为拿不到时间戳就永久用旧结果）。
  static String _keyOf(String path) {
    try {
      final stat = File(path).statSync();
      return '$path|${stat.size}|${stat.modified.millisecondsSinceEpoch}';
    } on FileSystemException {
      return path;
    }
  }

  @visibleForTesting
  static void clearCache() {
    _cache.clear();
    scanCount = 0;
  }
}
