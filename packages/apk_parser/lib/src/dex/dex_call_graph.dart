import 'dart:typed_data';

import 'dex_method_bodies.dart';
import 'sensitive_api_catalog.dart';
import 'dex_structure.dart';

/// 一条类到类的调用边。
///
/// 边是**静态引用**：某个方法体里出现了 `invoke-*` 指向目标类的某个方法。
/// 它不等于运行时会走到（反射、接口分发、条件分支都可能绕过），所以界面
/// 上必须写成「调用关系」而不是「调用链」。
class DexClassCallEdge {
  /// 调用者类下标（[DexClassCallGraph.classes] 的下标）。
  final int caller;

  /// 被调用类下标。
  final int callee;

  /// 这条边上的调用点数量。
  final int callSites;

  const DexClassCallEdge({
    required this.caller,
    required this.callee,
    required this.callSites,
  });

  @override
  String toString() => 'DexClassCallEdge($caller → $callee ×$callSites)';
}

/// 一个类对某条敏感 API 规则的调用。
class DexSensitiveApiHit {
  /// 调用者类下标。
  final int callerClass;

  /// 调用者方法名（不含原型；同名重载会合并，界面注明）。
  final String callerMethod;

  /// 命中的规则 id（[SensitiveApiCatalog]）。
  final String ruleId;

  /// 分类。
  final SensitiveApiCategory category;

  /// 调用点数量。
  final int callSites;

  const DexSensitiveApiHit({
    required this.callerClass,
    this.callerMethod = '',
    required this.ruleId,
    required this.category,
    required this.callSites,
  });

  @override
  String toString() =>
      'DexSensitiveApiHit(rule=$ruleId, caller=$callerClass, ×$callSites)';
}

/// 敏感方法的**上游**调用者（1 跳）。
class DexUpstreamCaller {
  /// 上游调用者类下标。
  final int callerClass;

  /// 上游调用者方法名。
  final String callerMethod;

  /// 调用点数。
  final int callSites;

  const DexUpstreamCaller({
    required this.callerClass,
    required this.callerMethod,
    required this.callSites,
  });
}

/// 一个类的调用度数与样本方法。
class DexClassNode {
  /// 类描述符，例如 `Lcom/example/Foo;`。
  final String descriptor;

  /// 出边数量（这个类调用了多少个类）。
  final int outClasses;

  /// 入边数量（有多少个类引用了这个类的方法）。
  final int inClasses;

  /// 调用点总数（出边）。
  final int outCallSites;

  const DexClassNode({
    required this.descriptor,
    required this.outClasses,
    required this.inClasses,
    required this.outCallSites,
  });
}

/// 类级调用图。
///
/// 只建**类到类**的边：方法级边在几十万调用点的应用上会让内存爆掉，而
/// 「这个类调用了谁 / 谁调用了这个类」已经能回答大部分「这是干什么的」。
/// 需要方法细节时走 [DexCallGraphBuilder.methodCallersOf] 的按需遍历。
class DexCallGraph {
  /// 全部类描述符（按首次出现顺序，不排序以省一次大排序）。
  final List<String> classes;

  /// 出边：caller 下标 → (callee 下标 → 调用点数)。
  final Map<int, Map<int, int>> outgoing;

  /// 入边：callee 下标 → (caller 下标 → 调用点数)。
  final Map<int, Map<int, int>> incoming;

  /// 扫描到的调用点总数。
  final int callSiteCount;

  /// 遍历的 DEX 数量。
  final int dexCount;

  /// 是否因上限截断（调用点或边数）。
  final bool truncated;

  /// 因畸形而跳过的类数量。
  final int skippedClasses;

  /// 敏感 API 命中（按调用者类 + 方法 + 规则聚合）。
  final List<DexSensitiveApiHit> sensitiveHits;

  /// 敏感命中是否因上限被截断。
  final bool sensitiveTruncated;

  /// 敏感方法（`类|方法`）→ 上游调用者（1 跳，已限量）。
  final Map<String, List<DexUpstreamCaller>> upstream;

  const DexCallGraph({
    required this.classes,
    required this.outgoing,
    required this.incoming,
    required this.callSiteCount,
    required this.dexCount,
    required this.truncated,
    required this.skippedClasses,
    this.sensitiveHits = const [],
    this.sensitiveTruncated = false,
    this.upstream = const {},
  });

  /// 某条敏感命中的上游调用者。
  List<DexUpstreamCaller> upstreamOf(DexSensitiveApiHit hit) =>
      upstream['${classes[hit.callerClass]}|${hit.callerMethod}'] ?? const [];

  /// 有敏感 API 调用的类下标集合。
  Set<int> get sensitiveClassIndices =>
      {for (final hit in sensitiveHits) hit.callerClass};

  /// 某个类的敏感 API 命中。
  List<DexSensitiveApiHit> sensitiveHitsOf(int index) => [
        for (final hit in sensitiveHits)
          if (hit.callerClass == index) hit,
      ];

  /// 分类 → 调用点数。
  Map<SensitiveApiCategory, int> sensitiveCategoryCounts() {
    final counts = <SensitiveApiCategory, int>{};
    for (final hit in sensitiveHits) {
      counts[hit.category] = (counts[hit.category] ?? 0) + hit.callSites;
    }
    return counts;
  }

  bool get isEmpty => classes.isEmpty;

  /// 按出边数量降序取前 [limit] 个类（同分按描述符字典序，保证可复现）。
  List<DexClassNode> topByOutgoing({int limit = 30}) {
    final nodes = [
      for (var i = 0; i < classes.length; i++)
        DexClassNode(
          descriptor: classes[i],
          outClasses: outgoing[i]?.length ?? 0,
          inClasses: incoming[i]?.length ?? 0,
          outCallSites:
              outgoing[i]?.values.fold<int>(0, (sum, count) => sum + count) ??
                  0,
        ),
    ];
    nodes.sort((a, b) {
      final byOut = b.outClasses.compareTo(a.outClasses);
      if (byOut != 0) return byOut;
      final byIn = b.inClasses.compareTo(a.inClasses);
      if (byIn != 0) return byIn;
      return a.descriptor.compareTo(b.descriptor);
    });
    return nodes.take(limit).toList(growable: false);
  }

  /// 指定类的调用者（按调用点数降序）。
  List<DexClassCallEdge> callersOf(int index, {int limit = 50}) {
    final map = incoming[index];
    if (map == null) return const [];
    final edges = [
      for (final entry in map.entries)
        DexClassCallEdge(
          caller: entry.key,
          callee: index,
          callSites: entry.value,
        ),
    ];
    edges.sort((a, b) => b.callSites.compareTo(a.callSites));
    return edges.take(limit).toList(growable: false);
  }

  /// 指定类调用的其它类（按调用点数降序）。
  List<DexClassCallEdge> calleesOf(int index, {int limit = 50}) {
    final map = outgoing[index];
    if (map == null) return const [];
    final edges = [
      for (final entry in map.entries)
        DexClassCallEdge(
          caller: index,
          callee: entry.key,
          callSites: entry.value,
        ),
    ];
    edges.sort((a, b) => b.callSites.compareTo(a.callSites));
    return edges.take(limit).toList(growable: false);
  }
}

/// 类级调用图的构建器。
class DexCallGraphBuilder {
  DexCallGraphBuilder._();

  /// 一次构建最多处理的调用点。
  ///
  /// 与安全扫描的预算同一量级：调用点本身不稀有，但每个都建边会吃掉
  /// 几十 MB。超限时停止并置 [DexCallGraph.truncated]。
  static const int maxCallSites = 2000000;

  /// 一次构建最多创建的边数。
  static const int maxEdges = 200000;

  /// 一次构建最多记录多少条敏感调用（方法级）。
  static const int maxSensitiveHits = 2000;

  /// 每个敏感方法最多记录多少个上游调用者。
  static const int maxUpstreamPerMethod = 20;

  /// 从多个 DEX 构建类级调用图。
  ///
  /// [dexes] 的键是 DEX 名（`classes.dex`），只用于诊断；解析失败的 DEX
  /// 直接跳过并计数，不把失败当「没有调用」。
  ///
  /// 敏感 API 会**再走一遍**方法体：第一遍只能知道「谁直接调了敏感 API」，
  /// 要回答「谁调用了这个调用者」必须有第一遍的结果。第二遍只在真有命中时
  /// 才跑，且只保留每个敏感方法最多 [maxUpstreamPerMethod] 个上游。
  static DexCallGraph build(
    Map<String, Uint8List> dexes, {
    int maxCallSites = maxCallSites,
    int maxEdges = maxEdges,
    bool detectSensitiveApis = true,
  }) {
    final indices = <String, int>{};
    final classes = <String>[];
    final outgoing = <int, Map<int, int>>{};
    final incoming = <int, Map<int, int>>{};
    var callSiteCount = 0;
    var edgeCount = 0;
    var truncated = false;
    var skippedClasses = 0;
    var dexCount = 0;

    int intern(String descriptor) {
      final existing = indices[descriptor];
      if (existing != null) return existing;
      final index = classes.length;
      indices[descriptor] = index;
      classes.add(descriptor);
      return index;
    }

    // 方法级敏感命中：调用者类|方法|规则 → 调用点数。
    final sensitiveCounts = <String, int>{};
    final sensitiveMeta = <String, List<Object>>{};
    final sensitiveKeys = <String>{};
    var sensitiveTruncated = false;

    void walk(void Function(DexCallSite site) onSite) {
      for (final entry in dexes.entries) {
        final bytes = entry.value;
        final structure = DexStructure.read(entry.key, bytes);
        if (structure.section('class_defs') == null) {
          if (dexCount == 0) skippedClasses++;
          continue;
        }
        dexCount++;
        DexMethodBodies.walk(bytes, structure, onCallSite: onSite);
      }
    }

    dexCount = 0;
    walk((site) {
      if (callSiteCount >= maxCallSites || edgeCount >= maxEdges) {
        truncated = true;
        return;
      }
      final targetClass = site.target.classDescriptor;
      if (!targetClass.startsWith('L') || !targetClass.endsWith(';')) return;
      final callerClass = site.callerClassDescriptor;
      if (!callerClass.startsWith('L') || !callerClass.endsWith(';')) return;
      callSiteCount++;
      final caller = intern(callerClass);
      if (detectSensitiveApis) {
        final rule = SensitiveApiCatalog.match(targetClass, site.target.name);
        if (rule != null) {
          if (sensitiveCounts.length >= maxSensitiveHits) {
            sensitiveTruncated = true;
          } else {
            final key = '$callerClass|${site.callerMethodName}|${rule.id}';
            sensitiveCounts[key] = (sensitiveCounts[key] ?? 0) + 1;
            sensitiveMeta[key] = [
              caller,
              site.callerMethodName,
              rule.id,
              rule.category,
            ];
            sensitiveKeys.add('$targetClass|${site.target.name}');
          }
        }
      }
      final callee = intern(targetClass);
      if (caller == callee) return; // 自调用不建边，避免噪声
      final out = outgoing.putIfAbsent(caller, () => {});
      final previous = out[callee];
      if (previous == null) {
        edgeCount++;
        out[callee] = 1;
        incoming.putIfAbsent(callee, () => {})[caller] = 1;
      } else {
        out[callee] = previous + 1;
        final inMap = incoming.putIfAbsent(callee, () => {});
        inMap[caller] = (inMap[caller] ?? 0) + 1;
      }
    });

    final sensitiveHits = <DexSensitiveApiHit>[
      for (final entry in sensitiveCounts.entries)
        if (sensitiveMeta[entry.key] != null)
          DexSensitiveApiHit(
            callerClass: sensitiveMeta[entry.key]![0] as int,
            callerMethod: sensitiveMeta[entry.key]![1] as String,
            ruleId: sensitiveMeta[entry.key]![2] as String,
            category: sensitiveMeta[entry.key]![3] as SensitiveApiCategory,
            callSites: entry.value,
          ),
    ]..sort((a, b) => b.callSites.compareTo(a.callSites));

    // 第二遍：只为敏感方法找上游（1 跳）。命中为空时完全不跑。
    final upstream = <String, List<DexUpstreamCaller>>{};
    if (detectSensitiveApis && sensitiveKeys.isNotEmpty) {
      walk((site) {
        final targetKey = '${site.target.classDescriptor}|${site.target.name}';
        if (!sensitiveKeys.contains(targetKey)) return;
        final callerClass = site.callerClassDescriptor;
        if (!callerClass.startsWith('L') || !callerClass.endsWith(';')) return;
        final list = upstream.putIfAbsent(targetKey, () => []);
        if (list.length >= maxUpstreamPerMethod) return;
        final index = intern(callerClass);
        final method = site.callerMethodName;
        final existing = list.indexWhere(
          (item) => item.callerClass == index && item.callerMethod == method,
        );
        if (existing >= 0) {
          final item = list[existing];
          list[existing] = DexUpstreamCaller(
            callerClass: item.callerClass,
            callerMethod: item.callerMethod,
            callSites: item.callSites + 1,
          );
        } else {
          list.add(
            DexUpstreamCaller(
              callerClass: index,
              callerMethod: method,
              callSites: 1,
            ),
          );
        }
      });
    }

    return DexCallGraph(
      classes: classes,
      outgoing: outgoing,
      incoming: incoming,
      callSiteCount: callSiteCount,
      dexCount: dexCount,
      truncated: truncated,
      skippedClasses: skippedClasses,
      sensitiveHits: sensitiveHits,
      sensitiveTruncated: sensitiveTruncated,
      upstream: upstream,
    );
  }
}
