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
}
