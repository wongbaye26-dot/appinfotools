// AI 证据包本地准备阶段性能探针（**不是**质量门禁的一部分，默认 `flutter test`
// 不会跑到它）。
//
// 用法：
//   NO_PROXY=127.0.0.1,localhost,::1 \
//     ~/development/flutter/bin/flutter test tool/perf_probe_ai_evidence_test.dart
// 指定样本：
//   BENCH_FILES=a.apk:b.xapk flutter test tool/perf_probe_ai_evidence_test.dart
//
// 它只测量**不依赖真实模型 Key** 的本地部分：无头分析、证据包构建、批量拆分与
// prompt 序列化大小。真实模型请求耗时 / token / 费用不在这里，也不能由这些
// 数字推算 —— `estimatedTokens` 是 `字符数 / 4` 的粗估，不是分词器计数。
//
// 断言只钉住「跑得完、能出证据包」；时间数字不参与断言。

import 'dart:convert';
import 'dart:io';

import 'package:ai_evidence/ai_evidence.dart';
import 'package:app_analysis/app_analysis.dart';
import 'package:flutter_test/flutter_test.dart';

const _defaultFiles = [
  'test/fixtures/apk/icon-png.apk',
  'test/fixtures/apk/manifest-extra-fixture.apk',
];

void main() {
  final raw = Platform.environment['BENCH_FILES'] ?? '';
  final files = raw.isEmpty ? _defaultFiles : raw.split(':');

  test('AI 证据包本地准备阶段耗时与规模', () async {
    final out = StringBuffer();
    for (final file in files) {
      if (!File(file).existsSync()) {
        out.writeln(jsonEncode({'file': file, 'skipped': 'not found'}));
        continue;
      }

      final swAnalyze = Stopwatch()..start();
      final outcome = await HeadlessAnalyzer.analyze(
        file,
        scanSecrets: true,
        callGraph: true,
      );
      swAnalyze.stop();
      expect(outcome, isNotNull, reason: '$file 应当能分析');

      final swBuild = Stopwatch()..start();
      final package = AiCli.buildEvidence(outcome!.json);
      swBuild.stop();

      final swPrompt = Stopwatch()..start();
      var promptChars = 0;
      var maxBatchTokens = 0;
      for (final batch in package.batches) {
        final prompt = renderEvidencePrompt(batch);
        promptChars += prompt.length;
        if (batch.estimatedTokens > maxBatchTokens) {
          maxBatchTokens = batch.estimatedTokens;
        }
      }
      swPrompt.stop();

      final security = outcome.json['security'];
      final securityFindings = security is Map && security['findings'] is List
          ? (security['findings'] as List).length
          : 0;
      out.writeln(jsonEncode({
        'file': file,
        'bytes': File(file).lengthSync(),
        'securityFindings': securityFindings,
        'analysisMs': swAnalyze.elapsedMilliseconds,
        'evidenceBuildMs': swBuild.elapsedMicroseconds / 1000,
        'promptRenderMs': swPrompt.elapsedMicroseconds / 1000,
        'items': package.items.length,
        'omittedItems': package.omittedItems,
        'skippedSecrets': package.skippedSecrets,
        'batches': package.batches.length,
        'estimatedTokens': package.estimatedTokens,
        'maxBatchTokens': maxBatchTokens,
        'promptChars': promptChars,
        'budgetExceeded': package.coverage.budgetExceeded,
        'sufficiency': package.sufficiency.toJson(),
      }));
    }
    // ignore: avoid_print
    print(out.toString().trim());
  }, timeout: const Timeout(Duration(minutes: 10)));
}
