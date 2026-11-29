// 契约收紧后的守门测试：`required` 里的每个键在真实输出里都必须存在且非 null。
//
// 为什么需要它：schema 之前只 required 三个键，一份只有
// `reportSchemaVersion/findings/security` 的 JSON 也算“符合契约”，
// 这让「报告符合 schema」这句话几乎没有信息量。收紧之后，至少能保证
// 消费方按文档去读 `inputArtifact`/`application`/`coverage` 时不会拿到 null。
import 'dart:convert';
import 'dart:io';

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/models/analysis/package_analysis_result.dart';
import 'package:apk_info_tool/utils/analysis_report.dart';
import 'package:flutter_test/flutter_test.dart';

final _result = PackageAnalysisResult(
  platform: PackagePlatform.android,
  fileName: const FieldValue<String>.extracted(
    'example.apk',
    source: FieldSource.fileSystem,
  ),
  fileSize:
      const FieldValue<int>.extracted(2048, source: FieldSource.fileSystem),
  sha256: const FieldValue<String>.extracted('abc123',
      source: FieldSource.fileSystem),
  appName: const FieldValue<String>.extracted('Example',
      source: FieldSource.builtinParser),
  packageId: const FieldValue<String>.extracted(
    'com.example.app',
    source: FieldSource.builtinParser,
  ),
  android: AndroidPackageInfo(
      permissions: const FieldValue<List<String>>.extracted(
    ['INTERNET'],
    source: FieldSource.builtinParser,
  )),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('GUI 报告满足契约的 required 键', () {
    final schema = jsonDecode(
      File('docs/contracts/analysis-report-v16.schema.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final required = (schema['required'] as List).cast<String>();
    expect(required, containsAll(['inputArtifact', 'application', 'coverage']));

    final report = jsonDecode(AnalysisReport.renderJson(
      _result,
      generatedAt: DateTime.utc(2026, 11, 29, 12, 0, 0),
      t: AppLocale.en.buildSync(),
    )) as Map<String, dynamic>;

    for (final key in required) {
      expect(report.containsKey(key), isTrue, reason: '缺 required 键 $key');
    }
    // `security` 允许为 null：它表示“本次没做安全分析”，键必须在、值可以是 null。
    // 其余 required 键是给消费方直接读的，为 null 就等于没写。
    for (final key in [
      'reportSchemaVersion',
      'findings',
      'inputArtifact',
      'application',
      'coverage'
    ]) {
      expect(report[key], isNotNull, reason: 'required 键 $key 为 null');
    }
  });
}
