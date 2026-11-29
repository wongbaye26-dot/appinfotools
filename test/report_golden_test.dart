// 黄金样本的本地守门：文件存在、可解析、满足契约的 required 键。
//
// 生成器在 `tool/golden/report_golden_test.dart`（不在 `test/` 下，避免每次
// 全量测试都重算一遍真实 APK）。这里只读已提交的产物，保证它没被改坏。
import 'dart:convert';
import 'dart:io';

import 'package:analysis_model/analysis_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('golden_gui.json 可解析且满足 v14 契约', () {
    final file = File('test/fixtures/report/golden_gui.json');
    expect(file.existsSync(), isTrue);

    final report = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    expect(report['reportSchemaVersion'], ReportSchema.version);
    // 与契约的 required 对齐：键必须在；除 security（允许 null）外非 null。
    for (final key in [
      'reportSchemaVersion',
      'findings',
      'security',
      'inputArtifact',
      'application',
      'coverage',
    ]) {
      expect(report.containsKey(key), isTrue, reason: '缺 required 键 $key');
    }
    expect(report['inputArtifact'], isNotNull);
    expect(report['application'], isNotNull);
    expect(report['coverage'], isNotNull);
  });
}
