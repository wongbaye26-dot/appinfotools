import 'dart:io';
import 'dart:typed_data';

import 'package:apk_parser/apk_parser.dart';
import 'package:archive/archive.dart';
import 'package:test/test.dart';

void main() {
  // 真实 dex 在仓库根的 test/fixtures 里（根测试与包测试共用一份夹具）。
  final netprobe = File('../../test/fixtures/dex/real-netprobe.dex');
  final opcodes = File('../../test/fixtures/dex/real-opcodes.dex');

  test('真实 DEX 建出类级调用边，且不含自环', () {
    final graph = DexCallGraphBuilder.build({
      'classes.dex': Uint8List.fromList(netprobe.readAsBytesSync()),
      'classes2.dex': Uint8List.fromList(opcodes.readAsBytesSync()),
    });
    expect(graph.dexCount, 2);
    expect(graph.classes, isNotEmpty);
    expect(graph.callSiteCount, greaterThan(0));
    expect(graph.outgoing, isNotEmpty);
    for (final entry in graph.outgoing.entries) {
      expect(entry.value.containsKey(entry.key), isFalse, reason: '自调用不应建边');
    }
  });

  test('调用点与边数上限会置 truncated，而不是静默截断', () {
    final bytes = Uint8List.fromList(netprobe.readAsBytesSync());
    final truncatedEdges = DexCallGraphBuilder.build(
      {'classes.dex': bytes},
      maxEdges: 0,
    );
    expect(truncatedEdges.truncated, isTrue);
    expect(truncatedEdges.outgoing, isEmpty);

    final truncatedSites = DexCallGraphBuilder.build(
      {'classes.dex': bytes},
      maxCallSites: 0,
    );
    expect(truncatedSites.truncated, isTrue);
  });

  test('callersOf / calleesOf 按调用点数降序', () {
    final graph = DexCallGraphBuilder.build({
      'classes.dex': Uint8List.fromList(netprobe.readAsBytesSync()),
    });
    final nodes = graph.topByOutgoing(limit: 5);
    expect(nodes, isNotEmpty);
    for (var i = 1; i < nodes.length; i++) {
      expect(
          nodes[i - 1].outClasses, greaterThanOrEqualTo(nodes[i].outClasses));
    }
    final index = graph.classes.indexOf(nodes.first.descriptor);
    final callees = graph.calleesOf(index);
    for (var i = 1; i < callees.length; i++) {
      expect(
          callees[i - 1].callSites, greaterThanOrEqualTo(callees[i].callSites));
    }
  });

  test('敏感 API 目录按类 + 方法匹配，通用方法不算', () {
    final location = SensitiveApiCatalog.match(
      'Landroid/location/LocationManager;',
      'requestLocationUpdates',
    );
    expect(location?.category, SensitiveApiCategory.location);

    final imei = SensitiveApiCatalog.match(
      'Landroid/telephony/TelephonyManager;',
      'getImei',
    );
    expect(imei?.category, SensitiveApiCategory.deviceId);

    final apps = SensitiveApiCatalog.match(
      'Landroid/content/pm/PackageManager;',
      'getInstalledPackages',
    );
    expect(apps?.category, SensitiveApiCategory.installedApps);

    // 同一个类里的其它方法不命中。
    expect(
      SensitiveApiCatalog.match(
        'Landroid/telephony/TelephonyManager;',
        'getNetworkOperator',
      ),
      isNull,
    );
    // 通用日志不算敏感。
    expect(
      SensitiveApiCatalog.match('Landroid/util/Log;', 'd'),
      isNull,
    );
  });

  test('真实 APK：敏感调用聚合到调用者类与分类', () {
    final apk = File('/tmp/fdroid.apk');
    if (!apk.existsSync()) {
      markTestSkipped('缺少 /tmp/fdroid.apk');
      return;
    }
    final archive = ZipDecoder().decodeBytes(apk.readAsBytesSync());
    final dexes = <String, Uint8List>{};
    for (final file in archive.files) {
      if (!file.isFile) continue;
      if (!RegExp(r'^classes\d*\.dex$').hasMatch(file.name)) continue;
      dexes[file.name] = Uint8List.fromList(file.content as List<int>);
    }
    expect(dexes, isNotEmpty);

    final graph = DexCallGraphBuilder.build(dexes);
    expect(graph.sensitiveHits, isNotEmpty);
    expect(
      graph.sensitiveClassIndices.length,
      greaterThan(0),
    );
    // F-Droid 客户端会列已安装应用，这是它的核心功能。
    expect(
      graph.sensitiveHits.any(
        (hit) => hit.category == SensitiveApiCategory.installedApps,
      ),
      isTrue,
    );
    for (final hit in graph.sensitiveHits) {
      expect(hit.callSites, greaterThan(0));
      expect(hit.callerClass, lessThan(graph.classes.length));
      expect(hit.callerMethod, isNotEmpty);
    }
    // 方法级上游：至少有一个敏感方法能被别的类/方法调到。
    expect(
      graph.upstream.values.any((list) => list.isNotEmpty),
      isTrue,
    );
    for (final list in graph.upstream.values) {
      expect(list.length,
          lessThanOrEqualTo(DexCallGraphBuilder.maxUpstreamPerMethod));
      for (final caller in list) {
        expect(caller.callerMethod, isNotEmpty);
        expect(caller.callSites, greaterThan(0));
      }
    }
  });

  test('坏 DEX 被跳过，不抛也不把失败当「没有调用」', () {
    final graph = DexCallGraphBuilder.build({
      'broken.dex': Uint8List.fromList([0, 1, 2, 3]),
    });
    expect(graph.dexCount, 0);
    expect(graph.skippedClasses, 1);
  });

  group('findPaths —— N 跳静态路径查询', () {
    // 0=A, 1=B, 2=C, 3=D, 4=E
    // A→B(5), A→C(1), B→C(2), B→D(1), C→E(1), D→E(2)
    DexCallGraph graph() {
      const classes = [
        'Lcom/example/A;',
        'Lcom/example/B;',
        'Lcom/example/C;',
        'Lcom/example/D;',
        'Lcom/example/E;',
      ];
      final outgoing = {
        0: {1: 5, 2: 1},
        1: {2: 2, 3: 1},
        2: {4: 1},
        3: {4: 2},
      };
      final incoming = <int, Map<int, int>>{};
      for (final entry in outgoing.entries) {
        for (final edge in entry.value.entries) {
          incoming.putIfAbsent(edge.key, () => {})[entry.key] = edge.value;
        }
      }
      return DexCallGraph(
        classes: classes,
        outgoing: outgoing,
        incoming: incoming,
        callSiteCount: 0,
        dexCount: 1,
        truncated: false,
        skippedClasses: 0,
      );
    }

    test('按跳数从少到多返回路径，同层按调用点数降序', () {
      final result = graph().findPaths(0, 4, maxHops: 3);
      expect(result.truncated, isFalse);
      expect(result.paths.map((p) => p.hops), [2, 3, 3]);
      expect(result.paths[0].classes, [0, 2, 4]);
      expect(result.paths[0].callSites, [1, 1]);
      // 3 跳：A→B→C→E 先于 A→B→D→E（B 的邻居 C 调用点更多）
      expect(result.paths[1].classes, [0, 1, 2, 4]);
      expect(result.paths[1].callSites, [5, 2, 1]);
      expect(result.paths[2].classes, [0, 1, 3, 4]);
      expect(result.paths[2].callSites, [5, 1, 2]);
    });

    test('跳数不足时不返回路径，且不标记截断', () {
      final result = graph().findPaths(0, 4, maxHops: 1);
      expect(result.isEmpty, isTrue);
      expect(result.truncated, isFalse);
    });

    test('不重复经过同一个类（环不会无限展开）', () {
      final cyclic = DexCallGraph(
        classes: const ['LA;', 'LB;', 'LC;'],
        outgoing: {
          0: {1: 1},
          1: {0: 1, 2: 1},
        },
        incoming: {
          0: {1: 1},
          1: {0: 1},
          2: {1: 1},
        },
        callSiteCount: 0,
        dexCount: 1,
        truncated: false,
        skippedClasses: 0,
      );
      final result = cyclic.findPaths(0, 2, maxHops: 6);
      expect(result.paths, hasLength(1));
      expect(result.paths.single.classes, [0, 1, 2]);
      expect(result.truncated, isFalse);
    });

    test('条数上限与展开预算会置 truncated', () {
      // 0 直接连到 1/2/3，三者都连到 4
      final wide = DexCallGraph(
        classes: const ['LA;', 'LB;', 'LC;', 'LD;', 'LE;'],
        outgoing: {
          0: {1: 3, 2: 2, 3: 1},
          1: {4: 1},
          2: {4: 1},
          3: {4: 1},
        },
        incoming: {
          1: {0: 3},
          2: {0: 2},
          3: {0: 1},
          4: {1: 1, 2: 1, 3: 1},
        },
        callSiteCount: 0,
        dexCount: 1,
        truncated: false,
        skippedClasses: 0,
      );
      final capped = wide.findPaths(0, 4, maxHops: 2, maxPaths: 2);
      expect(capped.paths, hasLength(2));
      expect(capped.truncated, isTrue);

      final starved = wide.findPaths(0, 4, maxHops: 2, maxExpanded: 1);
      expect(starved.paths, isEmpty);
      expect(starved.truncated, isTrue);
    });

    test('同类、越界下标与无出边的类返回空结果', () {
      final g = graph();
      expect(g.findPaths(0, 0).isEmpty, isTrue);
      expect(g.findPaths(-1, 4).isEmpty, isTrue);
      expect(g.findPaths(0, 99).isEmpty, isTrue);
      expect(g.findPaths(4, 0).isEmpty, isTrue);
      expect(g.findPaths(0, 4).truncated, isFalse);
    });
  });
}
