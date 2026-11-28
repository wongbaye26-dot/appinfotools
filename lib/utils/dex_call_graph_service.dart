import 'dart:typed_data';

import 'package:apk_parser/apk_parser.dart';
import 'package:logging/logging.dart';

/// 从安装包里读 DEX 并构建类级调用图。
///
/// 与库识别共用同一条读取路径（[ApkReader]），但预算独立：调用图遍历
/// 每个方法体的指令，比只读 `string_ids` 贵得多，所以总字节上限更小。
/// 超限时返回 `truncated` 的图，而不是假装扫描完整。
class DexCallGraphService {
  DexCallGraphService._();

  static final Logger _log = Logger('DexCallGraphService');

  /// 一次最多解压多少 DEX 字节（含多 dex）。
  static const int maxDexBytes = 96 * 1024 * 1024;

  /// 单个 DEX 的上限；超过就跳过并记录，不静默当成「没有调用」。
  static const int maxSingleDexBytes = 32 * 1024 * 1024;

  static Future<DexCallGraph> load(String apkPath) async {
    final reader = ApkReader();
    final open = await reader.open(apkPath);
    if (!open.isOk) {
      reader.close();
      return const DexCallGraph(
        classes: [],
        outgoing: {},
        incoming: {},
        callSiteCount: 0,
        dexCount: 0,
        truncated: false,
        skippedClasses: 0,
      );
    }
    final dexes = <String, Uint8List>{};
    var total = 0;
    try {
      final names = reader.listFiles();
      final dexNames = names
          .where((name) => RegExp(r'^classes\d*\.dex$').hasMatch(name))
          .toList(growable: false)
        ..sort();
      for (final name in dexNames) {
        final bytes = reader.readFile(name);
        if (bytes == null) continue;
        if (bytes.length > maxSingleDexBytes) {
          _log.warning('跳过过大的 DEX：$name (${bytes.length} B)');
          continue;
        }
        total += bytes.length;
        if (total > maxDexBytes) {
          _log.warning('DEX 总量超过预算，停止收集：$total B');
          break;
        }
        dexes[name] = bytes;
      }
    } finally {
      reader.close();
    }
    return DexCallGraphBuilder.build(dexes);
  }
}
