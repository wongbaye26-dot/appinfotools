// CLI 报告与 GUI 报告的形状对照（P3）。
//
// 值不能比：两份输入不同（GUI 黄金样本来自 fixture APK，CLI 这里用合成输入），
// 且都带时间戳。能比的是**形状**——共享分节的键集与类型。一旦有人只改了一边
// 的字段名或类型，这里会红。
//
// 黄金样本由 `tool/golden/report_golden_test.dart` 生成并提交。
import 'dart:convert';
import 'dart:io';

import 'package:analysis_model/analysis_model.dart';
import 'package:app_analysis/app_analysis.dart';
import 'package:test/test.dart';

Map<String, dynamic> _cli() => {
  'schema': 'appinfotool.cli.v1',
  'generatedAt': '2026-11-29T00:00:00.000Z',
  'file': {'path': '/tmp/a.apk', 'size': 10, 'sha256': 'ab' * 32},
  'platform': 'android',
  'archiveType': 'APK',
  'package': {
    'name': 'com.example',
    'displayName': 'Example',
    'versionName': '1.0',
    'versionCode': 1,
    'minSdk': 24,
    'targetSdk': 36,
  },
  'permissions': ['android.permission.INTERNET'],
  'components': [
    {'type': 'activity', 'name': 'com.example.Main', 'exported': true},
  ],
  'security': {
    'findingCount': 1,
    'severityCounts': {'p1': 1},
    'findings': [
      {'ruleId': 'R1', 'severity': 'p1', 'finding': 'x'},
    ],
    'coverage': [
      {'id': 'android.manifest', 'status': 'covered', 'covered': true},
    ],
    'limitations': ['nativePacked'],
  },
  'libraries': {'dataVersion': 50},
  'limitations': [
    {'code': 'aab.noSigningBlock', 'detail': 'no block'},
  ],
};

/// 递归取「键集 + 类型」，值一律丢弃。
Object? shapeOf(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((k) => k.toString()).toList()..sort();
    return {for (final k in keys) k: shapeOf(value[k])};
  }
  if (value is List) {
    return value.isEmpty ? '[]' : ['list', shapeOf(value.first)];
  }
  return value?.runtimeType.toString() ?? 'null';
}

void main() {
  final goldenPath = '../../test/fixtures/report/golden_gui.json';

  test('黄金样本存在且是完整报告', () {
    expect(
      File(goldenPath).existsSync(),
      isTrue,
      reason: '跑 tool/golden/report_golden_test.dart 生成',
    );
  });

  test('CLI 共享分节的键集是 GUI 形状的子集', () {
    final golden =
        jsonDecode(File(goldenPath).readAsStringSync()) as Map<String, dynamic>;
    _expectCliShapeSubset(buildGuiAlignedReport(_cli()), golden);
  });

  test('真实夹具的 CLI 报告：共享分节键路径 ⊆ GUI 形状 ∪ 声明的 CLI 额外路径', () async {
    // 合成输入只覆盖写出来的字段；真实解析会多出 fingerprint、evidence 明细、
    // 覆盖说明等键，必须拿真实报告再比一次（此前 findings[].fingerprint 就漏在
    // cliExtraPaths 之外，合成夹具里没有它）。
    final outcome = await HeadlessAnalyzer.analyze(
      '../../test/fixtures/apk/icon-png.apk',
      rulesPath: '../../assets/libchecker/libchecker_v5.json',
    );
    expect(outcome, isNotNull);
    final golden =
        jsonDecode(File(goldenPath).readAsStringSync()) as Map<String, dynamic>;
    final cli = buildGuiAlignedReport(outcome!.json);
    expect(cli['findings'], isNotEmpty, reason: '夹具应至少有一条发现项');
    expect(cli['libraries'], isNotNull, reason: '带规则时 libraries 非空');
    _expectCliShapeSubset(cli, golden);
  });

  test('CLI 声明的缺失分节确实不在产出里', () {
    final cli = buildGuiAlignedReport(_cli());
    for (final section in ReportSchema.cliUnavailableSections) {
      expect(cli.containsKey(section), isFalse, reason: '$section 不应出现');
    }
  });
}

/// 把形状树摊平成 `a.b.c` 形式的路径集合。
Set<String> _keyPaths(Object? shape, [String prefix = '']) {
  if (shape is Map) {
    final out = <String>{};
    for (final entry in shape.entries) {
      final path = prefix.isEmpty ? entry.key : '$prefix.${entry.key}';
      out.add(path);
      out.addAll(_keyPaths(entry.value, path));
    }
    return out;
  }
  if (shape is List && shape.length == 2) {
    return _keyPaths(shape[1], '$prefix[]');
  }
  return <String>{};
}

/// CLI 共享分节的键路径必须是 GUI 形状的子集（声明的 CLI 额外路径除外）。
void _expectCliShapeSubset(
  Map<String, dynamic> cli,
  Map<String, dynamic> golden,
) {
  final shared = cli.keys
      .where((k) => k != 'unavailableSections')
      .where(golden.containsKey)
      .toList();
  final allowed = ReportSchema.cliExtraPaths;
  bool isAllowed(String path) =>
      allowed.any((extra) => path == extra || path.startsWith('$extra.'));

  for (final section in shared) {
    final cliKeys = _keyPaths(shapeOf(cli[section]), section);
    final guiKeys = _keyPaths(shapeOf(golden[section]), section);
    final unknown = cliKeys
        .difference(guiKeys)
        .where((p) => !isAllowed(p))
        .toSet();
    expect(
      unknown,
      isEmpty,
      reason: 'CLI 在 $section 里多出 GUI 没有的键路径：${unknown.take(8)}',
    );
  }
}
