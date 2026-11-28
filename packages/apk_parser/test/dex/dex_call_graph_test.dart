import 'dart:io';
import 'dart:typed_data';

import 'package:apk_parser/apk_parser.dart';
import 'package:apk_parser/src/dex/dex_call_graph.dart';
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

  test('坏 DEX 被跳过，不抛也不把失败当「没有调用」', () {
    final graph = DexCallGraphBuilder.build({
      'broken.dex': Uint8List.fromList([0, 1, 2, 3]),
    });
    expect(graph.dexCount, 0);
    expect(graph.skippedClasses, 1);
  });
}
