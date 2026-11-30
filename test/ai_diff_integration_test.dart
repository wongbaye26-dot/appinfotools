/// Stage 5 端到端：两个真实 APK → 差异 → 证据 → 对比研判 → 契约校验。
///
/// 夹具是两份不同的真实包（不是同一应用的原包/加固包，本仓库没有那种成对样本）。
/// 这仍然验证了整条链路：真实解析产出的字段/集合差异能折成证据并被编排层接受；
/// 「同一应用原包 vs 加固包」只在数据来源上不同，不再经过别的代码路径。
library;

import 'dart:convert';
import 'dart:io';

import 'package:ai_analysis/ai_analysis.dart';
import 'package:ai_provider/ai_provider.dart';
import 'package:analysis_model/analysis_model.dart';
import 'package:analysis_model/schema_validation.dart';
import 'package:apk_info_tool/apkparser/analysis_builder.dart';
import 'package:apk_info_tool/apkparser/apk_info.dart';
import 'package:apk_info_tool/models/analysis/package_analysis_result.dart';
import 'package:apk_info_tool/models/analysis/package_diff_adapter.dart';
import 'package:flutter_test/flutter_test.dart';

class _EchoProvider implements AiProvider {
  final List<AiRequest> requests = [];

  @override
  String get name => 'Echo';

  @override
  String get model => 'echo-1';

  @override
  Future<AiResponse> complete(
    AiRequest request, {
    AiCancellationToken? cancel,
  }) async {
    requests.add(request);
    final prompt = request.messages.map((m) => m.content).join('\n');
    final ids = RegExp(r'"(ev_diff_[a-z0-9_]+)"')
        .allMatches(prompt)
        .map((m) => m.group(1)!)
        .toSet()
        .toList();
    final json = {
      'families': [
        {
          'id': 'permission_exposure',
          'status': ids.isEmpty ? 'unknown' : 'suspected',
          'severity': ids.isEmpty ? 'UNKNOWN' : 'LOW',
          'confidence': ids.isEmpty ? 'INSUFFICIENT' : 'MEDIUM',
          'evidenceIds': ids.take(2).toList(),
          'rationale': '差异维度来自引擎对比，不代表运行时行为。',
          'gaps': const <String>[],
        }
      ]
    };
    return AiResponse(
      text: jsonEncode(json),
      json: json,
      usage: const AiUsage(promptTokens: 10, completionTokens: 5),
      latency: Duration.zero,
    );
  }
}

PackageAnalysisResult _result(ApkInfo info, String path) =>
    AnalysisBuilder.buildAndroid(
      filePath: path,
      fileSize: File(path).lengthSync(),
      manifestSource: info.manifestSource,
      appName: info.label,
      packageId: info.packageName,
      version: info.versionName,
      buildNumber: info.versionCode?.toString(),
      minSdkVersion: info.sdkVersion,
      maxSdkVersion: info.maxSdkVersion,
      debuggable: info.applicationDebuggable,
      permissions: info.usesPermissions,
      components: info.components,
      nativeCodes: info.nativeCodes,
      structure: info.structure,
      security: info.securityResult,
      diagnostics: info.diagnostics,
    );

void main() {
  final baseFile = File('test/fixtures/apk/signed-v2-v3.apk');
  final targetFile = File('test/fixtures/apk/icon-png.apk');

  test('真实两包差异 → 证据 → 对比研判输出符合 ai-report-1', () async {
    expect(baseFile.existsSync() && targetFile.existsSync(), isTrue,
        reason: '缺少差异测试夹具');

    final base = await getApkInfo(baseFile.path);
    final target = await getApkInfo(targetFile.path);
    expect(base, isNotNull);
    expect(target, isNotNull);

    final diff = diffSubjects(
      diffSubjectOf(_result(base!, baseFile.path)),
      diffSubjectOf(_result(target!, targetFile.path)),
    );
    expect(diff.hasChanges, isTrue, reason: '两个不同包之间必须有差异');

    final builder = const DiffEvidenceBuilder(maxMembersPerSet: 6);
    final package = builder.packageOf(
      diff,
      baseArtifactId: 'sha256-base',
      targetArtifactId: 'sha256-target',
      coverage: const AnalysisCoverage(entries: [
        CoverageEntry(
            id: 'base:android.manifest', status: CoverageStatus.covered),
        CoverageEntry(
            id: 'target:android.manifest', status: CoverageStatus.covered),
      ]),
    );
    expect(package.sufficiency.canAnalyze, isTrue,
        reason: package.sufficiency.reasons.join(','));

    final provider = _EchoProvider();
    final result = await AiAnalysisOrchestrator(
      provider: provider,
      mode: AiAnalysisMode.diff,
      comparison: const AiComparison(
        baseArtifactId: 'sha256-base',
        targetArtifactId: 'sha256-target',
        baseLabel: 'base.apk',
        targetLabel: 'target.apk',
      ),
    ).analyze(package: package, engineVersion: '1.0.0', rulesVersion: '1');

    expect(result.refused, isFalse);
    expect(result.toJsonWithExecution()['comparison'], isNotNull);

    final schema = jsonDecode(
      File(
        '.agents/skills/appinfotool-security-report/references/output-schema.json',
      ).readAsStringSync(),
    ) as Map<String, dynamic>;
    final violations = validateJsonSchema(result.toJson(), schema);
    expect(violations, isEmpty,
        reason: violations.map((v) => v.toString()).join('\n'));

    // 每条引用都必须出现在这次发出去的证据里。
    final sent = {
      for (final batch in package.batches)
        for (final item in batch.items) item.id
    };
    for (final family in result.families) {
      for (final id in family.evidenceIds) {
        expect(sent, contains(id));
      }
    }

    // 对比提示必须显式给出方向，避免模型反着讲。
    final system = provider.requests.first.messages.first.content;
    expect(system, contains('BASE'));
    expect(system, contains('TARGET'));
  });
}
