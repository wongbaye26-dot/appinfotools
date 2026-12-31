// 本地探针：打印样本当前产出的发现项基线（ruleId / severity / confidence）与
// 覆盖维度基线（id / status / covered / limit），用于更新
// `test/samples/manifest.json` 的 `expectedFindings` 与 `expectedCoverage`。
//
// 不进门禁。运行：
//   APPINFOTOOL_SAMPLE_MANIFEST=test/samples/manifest.json \
//   APPINFOTOOL_SAMPLES=/tmp/appinfotool_samples \
//   flutter test tool/sample_baseline_probe_test.dart --reporter expanded
//
// 输出的是「引擎当前结论」的快照，不是外部核对过的事实 —— 更新清单时
// 必须逐条 review 差异（新增 / 消失 / 等级变化），不能无脑覆盖。

import 'dart:convert';
import 'dart:io';

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/apkparser/analysis_builder.dart';
import 'package:apk_info_tool/apkparser/apk_info.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/ipaparser/ipa_parse_task.dart';
import 'package:apk_info_tool/utils/analysis_report.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/support/sample_manifest.dart';

void main() {
  final manifest = SampleManifest.fromEnvironment();
  test('打印样本发现项基线', () async {
    if (manifest == null) {
      // ignore: avoid_print
      print('未设置 APPINFOTOOL_SAMPLE_MANIFEST');
      return;
    }
    final out = <String, dynamic>{};
    for (final sample in manifest.samples) {
      final file = manifest.fileOf(sample);
      final result = switch (sample.kind) {
        ManifestSampleKind.android => await _androidResult(file.path),
        ManifestSampleKind.ios => await _iosResult(file.path),
      };
      final json = jsonDecode(AnalysisReport.renderJson(
        result,
        generatedAt: DateTime.utc(2026, 12, 29),
        t: t,
      )) as Map<String, dynamic>;
      final findings =
          (json['findings'] as List? ?? const []).whereType<Map>().toList();
      final baseline = findings
          .map((f) => {
                'ruleId': f['ruleId'],
                'severity': f['severity'],
                'confidence': f['confidence'],
              })
          .toList()
        ..sort((a, b) {
          final r = (a['ruleId'] as String).compareTo(b['ruleId'] as String);
          if (r != 0) return r;
          return (a['severity'] as String).compareTo(b['severity'] as String);
        });
      final coverage = json['coverage'] as Map?;
      final coverageBaseline = (coverage?['entries'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (e) => {
              'id': e['id'],
              'status': e['status'],
              'covered': e['covered'],
              'limit': e['limit'],
            },
          )
          .toList()
        ..sort(
          (a, b) => (a['id'] as String).compareTo(b['id'] as String),
        );
      out[sample.file] = {
        'findings': baseline,
        'coverage': coverageBaseline,
      };
    }
    // ignore: avoid_print
    print(const JsonEncoder.withIndent('  ').convert(out));
  });
}

Future<dynamic> _androidResult(String path) async {
  final info = await getApkInfo(path);
  final size = await File(path).length();
  return AnalysisBuilder.buildAndroid(
    filePath: path,
    fileSize: size,
    manifestSource: info?.manifestSource ?? FieldSource.unknown,
    appName: info?.label,
    packageId: info?.packageName,
    version: info?.versionName,
    buildNumber: info?.versionCode?.toString(),
    minSdkVersion: info?.sdkVersion,
    targetSdkVersion: info?.targetSdkVersion,
    maxSdkVersion: info?.maxSdkVersion,
    debuggable: info?.applicationDebuggable,
    permissions: info?.usesPermissions ?? const [],
    components: info?.components ?? const [],
    hardeningObservations: info?.hardeningObservations ?? const [],
    structure: info?.structure,
    security: info?.securityResult,
    diagnostics: info?.diagnostics ?? const [],
  );
}

Future<dynamic> _iosResult(String path) async {
  final size = await File(path).length();
  final task = await IpaParseTask.start(path);
  final succeeded =
      (await task.events.toList()).whereType<IpaParseSucceeded>().single;
  return AnalysisBuilder.buildIos(
    filePath: path,
    fileSize: size,
    analysis: succeeded.analysis,
  );
}
