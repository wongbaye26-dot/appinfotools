import 'dart:io';

import 'package:app_analysis/src/call_graph_cli.dart';
import 'package:test/test.dart';

/// 仓库内的真实 DEX 夹具（`test/fixtures/dex/real-opcodes.dex`）。
/// 包测试从 `packages/app_analysis` 运行，所以走相对路径；缺失时跳过而不是
/// 假装通过。
File? _fixture() {
  final file = File('../../test/fixtures/dex/real-opcodes.dex');
  return file.existsSync() ? file : null;
}

void main() {
  final fixture = _fixture();
  test('真实 DEX 产出类级图摘要', () {
    final section = CallGraphCli.build({
      'classes.dex': fixture!.readAsBytesSync(),
    });
    expect(section['classes'], greaterThan(0));
    expect(section['callSites'], greaterThan(0));
    expect(section['dexCount'], 1);
    expect(section['truncated'], isFalse);
    final top = section['topOutgoing'] as List;
    expect(top, isNotEmpty);
    expect((top.first as Map)['outClasses'], greaterThanOrEqualTo(0));
    expect(section['limitation'], contains('静态引用'));
  }, skip: fixture == null ? '缺少 test/fixtures/dex/real-opcodes.dex' : null);

  test('空输入不编造类与调用点', () {
    final section = CallGraphCli.build({});
    expect(section['classes'], 0);
    expect(section['callSites'], 0);
    expect(section['topOutgoing'], isEmpty);
    expect(section['sensitiveHits'], isEmpty);
  });
}
