import 'dart:io';

import 'package:apk_info_tool/utils/run_trace.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

void main() {
  test('正常退出后不再提示上次轨迹', () async {
    final dir = Directory.systemTemp.createTempSync('run_trace_clean');
    addTearDown(() => dir.deleteSync(recursive: true));

    await RunTrace.initAt(dir);
    RunTrace.mark('parse.start demo.apk');
    RunTrace.mark('analysis.done');
    RunTrace.markCleanExit();

    expect(await RunTrace.lastUncleanReport(), isNull);
  });

  test('没有 clean 标记时返回最后阶段，且不包含上一个会话', () async {
    final dir = Directory.systemTemp.createTempSync('run_trace_crash');
    addTearDown(() => dir.deleteSync(recursive: true));

    // 会话 A：正常退出
    await RunTrace.initAt(dir);
    RunTrace.mark('old.session.stage');
    RunTrace.markCleanExit();

    // 会话 B：模拟崩溃（不写 clean）
    await RunTrace.initAt(dir);
    RunTrace.mark('parse.start hardened.apk');
    RunTrace.mark('parse.result ok');

    final report = await RunTrace.lastUncleanReport();
    expect(report, isNotNull);
    expect(report, contains('parse.start hardened.apk'));
    expect(report, contains('parse.result ok'));
    // 上一次会话的标记不能混进来，否则会把旧崩溃误报成这次。
    expect(report, isNot(contains('old.session.stage')));
  });

  test('轨迹文件始终写在同一目录', () async {
    final dir = Directory.systemTemp.createTempSync('run_trace_path');
    addTearDown(() => dir.deleteSync(recursive: true));

    await RunTrace.initAt(dir);
    RunTrace.mark('x');

    final file = File(RunTrace.filePath!);
    expect(file.existsSync(), isTrue);
    expect(path.equals(file.parent.path, path.join(dir.path, 'logs')), isTrue);
    expect(file.readAsStringSync(), contains(' x'));
  });
}
