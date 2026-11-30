/// Stage 4 端到端：真实 APK → 证据包 → 编排 → 契约校验。
///
/// 用真实夹具包而不是手搓 mock 结果，是因为编排层最容易在「真实引擎产出的
/// 字段名/空值形态」上翻车（evidenceId 为空、覆盖维度名对不上等）。
/// 假 Provider 只替代模型，不替代解析与证据选择。
library;

import 'dart:convert';
import 'dart:io';

import 'package:ai_analysis/ai_analysis.dart';
import 'package:ai_evidence/ai_evidence.dart';
import 'package:ai_provider/ai_provider.dart';
import 'package:analysis_model/analysis_model.dart';
import 'package:analysis_model/schema_validation.dart';
import 'package:apk_info_tool/apkparser/apk_info.dart';
import 'package:flutter_test/flutter_test.dart';

class _ScriptedProvider implements AiProvider {
  _ScriptedProvider(this.answer);

  final Map<String, Object?> Function(List<String> ids) answer;
  final List<AiRequest> requests = [];

  @override
  String get name => 'Scripted';

  @override
  String get model => 'scripted-1';

  @override
  Future<AiResponse> complete(
    AiRequest request, {
    AiCancellationToken? cancel,
  }) async {
    requests.add(request);
    final prompt = request.messages.map((m) => m.content).join('\n');
    final ids = RegExp(r'"(ev_[a-z0-9]+)"')
        .allMatches(prompt)
        .map((m) => m.group(1)!)
        .toSet()
        .toList();
    return AiResponse(
      text: jsonEncode(answer(ids)),
      json: answer(ids),
      usage: const AiUsage(promptTokens: 100, completionTokens: 50),
      latency: const Duration(milliseconds: 5),
      finishReason: 'stop',
    );
  }
}

void main() {
  final fixture = File('test/fixtures/apk/signed-v2-v3.apk');

  test('真实 APK 的证据包能产出符合 ai-report-1 的研判结果', () async {
    expect(fixture.existsSync(), isTrue, reason: '缺少夹具 ${fixture.path}');
    final info = await getApkInfo(fixture.path);
    expect(info, isNotNull, reason: '夹具解析失败');

    final evidence = const EvidencePackageBuilder().build(
      artifactId: 'sha256-fixture',
      platform: 'android',
      coverage: const AnalysisCoverage(entries: [
        CoverageEntry(id: 'android.manifest', status: CoverageStatus.covered),
        CoverageEntry(
            id: 'android.dex.strings', status: CoverageStatus.covered),
      ]),
      security: info!.securityResult,
    );
    expect(evidence.batches, isNotEmpty);

    final provider = _ScriptedProvider((ids) {
      final cited = ids.isEmpty ? const <String>[] : [ids.first];
      return {
        'families': [
          {
            'id': 'permission_exposure',
            'status': ids.isEmpty ? 'unknown' : 'suspected',
            'severity': ids.isEmpty ? 'UNKNOWN' : 'MEDIUM',
            'confidence': ids.isEmpty ? 'INSUFFICIENT' : 'MEDIUM',
            'evidenceIds': cited,
            'rationale': ids.isEmpty ? '没有可引用的证据。' : '权限声明与本批证据一致。',
            'gaps': ids.isEmpty ? const ['no_evidence'] : const [],
          }
        ]
      };
    });

    final result = await AiAnalysisOrchestrator(provider: provider).analyze(
      package: evidence,
      engineVersion: '1.0.0',
      rulesVersion: '1',
    );
    expect(result.refused, isFalse);
    expect(result.families.map((f) => f.id), contains('permission_exposure'));

    final available =
        evidence.batches.expand((b) => b.items.map((i) => i.id)).toSet();
    for (final family in result.families) {
      for (final id in family.evidenceIds) {
        expect(available, contains(id), reason: '引用了不存在的证据 $id');
      }
    }

    final schema = jsonDecode(
      File(
        '.agents/skills/appinfotool-security-report/references/output-schema.json',
      ).readAsStringSync(),
    ) as Map<String, dynamic>;
    final violations = validateJsonSchema(result.toJson(), schema);
    expect(
      violations,
      isEmpty,
      reason: violations.map((v) => v.toString()).join('\n'),
    );

    final prompt = provider.requests.first.messages.last.content;
    expect(prompt.length, lessThan(200000));
    expect(prompt, isNot(contains('Malicious')));
  });
}
