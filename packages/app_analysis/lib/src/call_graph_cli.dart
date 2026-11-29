// CLI 的调用关系输出（V3 F07 / F09 补齐）。
//
// 复用 `apk_parser` 的 DexCallGraphBuilder：GUI 与 CLI 必须是同一张图，
// 否则同一个包两端给出不同的「谁调用了谁」。
//
// 输出刻意限量：类级图在真实应用上有几万个类，全量写进 JSON 会让结果
// 从「可读证据」变成「数据库转储」。这里只给摘要 + 出度 Top N + 敏感命中。

import 'dart:typed_data';

import 'package:apk_parser/apk_parser.dart';

class CallGraphCli {
  CallGraphCli._();

  /// 输出里最多列多少个「出度最高」的类。
  static const int topClasses = 30;

  /// 输出里最多列多少条敏感 API 命中与上游。
  static const int maxSensitiveHits = 50;

  static Map<String, dynamic> build(
    Map<String, Uint8List> dexes, {
    int top = topClasses,
  }) {
    final graph = DexCallGraphBuilder.build(dexes);

    final hits = graph.sensitiveHits.take(maxSensitiveHits).toList();
    return {
      'dexCount': graph.dexCount,
      'classes': graph.classes.length,
      'callSites': graph.callSiteCount,
      'truncated': graph.truncated,
      'sensitiveTruncated': graph.sensitiveTruncated,
      'topOutgoing': [
        for (final node in graph.topByOutgoing(limit: top))
          {
            'class': node.descriptor,
            'outClasses': node.outClasses,
            'inClasses': node.inClasses,
            'callSites': node.outCallSites,
          },
      ],
      'sensitiveHits': [
        for (final hit in hits)
          {
            'caller': graph.classes[hit.callerClass],
            'method': hit.callerMethod,
            'ruleId': hit.ruleId,
            'category': hit.category.name,
            'callSites': hit.callSites,
          },
      ],
      'upstream': {
        for (final entry in graph.upstream.entries.take(maxSensitiveHits))
          entry.key: [
            for (final caller in entry.value)
              {
                'caller': graph.classes[caller.callerClass],
                'method': caller.callerMethod,
                'callSites': caller.callSites,
              },
          ],
      },
      'limitation': '类级静态引用；不是运行时调用路径，敏感标注不等于数据实际外发。',
    };
  }
}
