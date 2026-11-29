// 生成 GUI 报告的黄金样本，供 CLI 的形状对照使用。
//
// 只做一次（`UPDATE_GOLDEN=1 flutter test tool/golden/report_golden_test.dart`），
// 产物提交进仓库。选 `test/fixtures/apk/signed-v2-v3.apk` 是因为它已入库、
// 内容固定，GUI 与 CLI 都能解析同一份输入。
//
// 黄金样本只钉**形状**（键集与类型），不钉数值：报告里有时间戳、哈希，
// 逐值比对会天天红。CLI 侧的对照在
// `packages/app_analysis/test/report_shape_parity_test.dart`。
import 'dart:convert';
import 'dart:io';

import 'package:apk_info_tool/apkparser/apk_info.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/apkparser/analysis_builder.dart';
import 'package:apk_info_tool/utils/analysis_report.dart';
import 'package:apk_info_tool/utils/report_extras.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('生成 GUI 黄金报告', () async {
    final path = 'test/fixtures/apk/signed-v2-v3.apk';
    final info = (await getApkInfo(path))!;
    final result = AnalysisBuilder.buildAndroid(
      filePath: path,
      fileSize: File(path).lengthSync(),
      manifestSource: info.manifestSource,
      appName: info.label,
      packageId: info.packageName,
      version: info.versionName,
      buildNumber: info.versionCode?.toString(),
      minSdkVersion: info.sdkVersion,
      targetSdkVersion: info.targetSdkVersion,
      debuggable: info.applicationDebuggable,
      permissions: info.usesPermissions,
      components: info.components,
      structure: info.structure,
      security: info.securityResult,
      diagnostics: info.diagnostics,
    );
    final extras =
        await ReportExtras.collect(result: result, archivePath: path);
    final json = AnalysisReport.renderJson(
      result,
      generatedAt: DateTime.utc(2026, 11, 29, 12, 0, 0),
      t: AppLocale.en.buildSync(),
      extras: extras,
    );

    const out = 'test/fixtures/report/golden_gui.json';
    File(out).writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(jsonDecode(json)),
    );
    // 形状摘要：键集与类型，提交后 CLI 侧只比这个。
    expect(File(out).existsSync(), isTrue);
  });
}
