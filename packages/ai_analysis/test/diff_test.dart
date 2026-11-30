/// 双包对比的证据与编排测试。
///
/// 用 `diffSubjects` 构造真实结构的 `PackageDiff`（而不是手写列表），
/// 这样 set id / field id 的口径与线上对比页完全一致。
library;

import 'dart:convert';

import 'package:ai_analysis/ai_analysis.dart';
import 'package:ai_evidence/ai_evidence.dart';
import 'package:ai_provider/ai_provider.dart';
import 'package:analysis_model/analysis_model.dart';
import 'package:test/test.dart';

class _FakeProvider implements AiProvider {
  _FakeProvider(this.answers);

  final List<Map<String, Object?>> answers;
  final List<AiRequest> requests = [];

  @override
  String get name => 'fake';

  @override
  String get model => 'fake-1';

  @override
  Future<AiResponse> complete(
    AiRequest request, {
    AiCancellationToken? cancel,
  }) async {
    requests.add(request);
    final json = answers[requests.length - 1];
    return AiResponse(
      text: jsonEncode(json),
      json: json,
      usage: const AiUsage(promptTokens: 10, completionTokens: 5),
      latency: Duration.zero,
    );
  }
}

PackageDiff _diff({
  List<String> addedPermissions = const ['CAMERA'],
  bool permissionsComparable = true,
  int? newMinSdk,
}) {
  final base = DiffSubject(
    fields: [
      (
        id: 'android.minSdkVersion',
        value: const FieldValue<Object?>.extracted(23,
            source: FieldSource.builtinParser)
      ),
    ],
    sets: {
      'android.permissions': const FieldValue<List<String>>.extracted(
        ['INTERNET'],
        source: FieldSource.builtinParser,
      ),
    },
  );
  final target = DiffSubject(
    fields: [
      (
        id: 'android.minSdkVersion',
        value: newMinSdk == null
            ? const FieldValue<Object?>.extracted(23,
                source: FieldSource.builtinParser)
            : FieldValue<Object?>.extracted(newMinSdk,
                source: FieldSource.builtinParser),
      ),
    ],
    sets: {
      'android.permissions': permissionsComparable
          ? FieldValue<List<String>>.extracted(
              ['INTERNET', ...addedPermissions],
              source: FieldSource.builtinParser,
            )
          : const FieldValue<List<String>>.hardenedUnknown(),
    },
  );
  return diffSubjects(base, target);
}

EvidencePackage _package(PackageDiff diff, {bool extra = false}) {
  final builder = DiffEvidenceBuilder();
  final items = builder.candidates(
    diff,
    baseArtifactId: 'sha256-base',
    targetArtifactId: 'sha256-target',
  );
  return const EvidencePackageBuilder().packCandidates(
    artifactId: 'diff:sha256-base->sha256-target',
    platform: 'android',
    coverage: const AnalysisCoverage(entries: [
      CoverageEntry(
          id: 'base:android.manifest', status: CoverageStatus.covered),
      CoverageEntry(
          id: 'target:android.manifest', status: CoverageStatus.covered),
    ]),
    candidates: items,
    hardened: extra,
    requireDynamicWhenHardened: false,
  );
}

void main() {
  test('新增权限折成一条带方向与两侧 ID 的证据', () {
    final diff = _diff(addedPermissions: ['CAMERA', 'READ_SMS']);
    final items = const DiffEvidenceBuilder().candidates(
      diff,
      baseArtifactId: 'sha256-base',
      targetArtifactId: 'sha256-target',
    );
    expect(items, hasLength(1));
    final item = items.single;
    expect(item.id, 'ev_diff_android_permissions_added');
    final payload = item.payload! as Map<String, Object?>;
    expect(payload['added'], ['CAMERA', 'READ_SMS']);
    expect(payload['baseArtifactId'], 'sha256-base');
    expect(payload['targetArtifactId'], 'sha256-target');
    expect(payload['direction'], 'added_or_removed');
  });

  test('无法比较的维度产出 unknown 证据，不产出「无变化」', () {
    final diff = _diff(permissionsComparable: false);
    final builder = DiffEvidenceBuilder();
    final items = builder.candidates(
      diff,
      baseArtifactId: 'a',
      targetArtifactId: 'b',
    );
    expect(items.single.id, 'ev_diff_android_permissions_unknown');
    expect((items.single.payload! as Map)['comparable'], isFalse);
    expect(builder.unknownSets(diff), ['android.permissions']);
  });

  test('字段变更逐条成证据，unknown 字段被跳过', () {
    final diff = _diff(addedPermissions: const [], newMinSdk: 24);
    final items = const DiffEvidenceBuilder().candidates(
      diff,
      baseArtifactId: 'a',
      targetArtifactId: 'b',
    );
    expect(
      items.map((i) => i.id),
      contains('ev_diff_android_minSdkVersion_changed'),
    );
  });

  test('无差异时引用为空 → 前置拒绝且不调用模型', () async {
    final provider = _FakeProvider([]);
    final result = await AiAnalysisOrchestrator(
      provider: provider,
      mode: AiAnalysisMode.diff,
      comparison: const AiComparison(
        baseArtifactId: 'sha256-base',
        targetArtifactId: 'sha256-target',
      ),
    ).analyze(
      package: _package(_diff(addedPermissions: const [])),
      engineVersion: '1.0.0',
      rulesVersion: '1',
    );
    expect(provider.requests, isEmpty);
    expect(result.refused, isTrue);
    expect(result.refusal!.code, 'diff_evidence_insufficient');
    expect(result.comparison!.targetArtifactId, 'sha256-target');
  });

  test('对比模式：模型引用本批证据时接受，并带上两侧信息', () async {
    final package = _package(_diff());
    final evidenceId = package.batches.single.items.single.id;
    final provider = _FakeProvider([
      {
        'families': [
          {
            'id': 'permission_exposure',
            'status': 'suspected',
            'severity': 'MEDIUM',
            'confidence': 'MEDIUM',
            'evidenceIds': [evidenceId],
            'rationale': 'target 新增相机权限，base 没有。',
            'gaps': const <String>[],
          }
        ]
      }
    ]);
    final result = await AiAnalysisOrchestrator(
      provider: provider,
      mode: AiAnalysisMode.diff,
      comparison: const AiComparison(
        baseArtifactId: 'sha256-base',
        targetArtifactId: 'sha256-target',
        baseLabel: 'base.apk',
        targetLabel: 'hardened.apk',
      ),
    ).analyze(
      package: package,
      engineVersion: '1.0.0',
      rulesVersion: '1',
    );
    expect(result.refused, isFalse);
    final json = result.toJsonWithExecution();
    expect(json['comparison'], containsPair('targetLabel', 'hardened.apk'));
    // 契约本体不含 comparison —— 否则输出校验必然报多键。
    expect(result.toJson().keys, isNot(contains('comparison')));
    expect(
      provider.requests.single.messages.first.content,
      contains('BASE'),
    );
  });

  test('加固标记进入限制项，对比模式不隐藏', () async {
    final package = _package(_diff(), extra: true);
    final evidenceId = package.batches.single.items.single.id;
    final provider = _FakeProvider([
      {
        'families': [
          {
            'id': 'integrity_tampering',
            'status': 'unknown',
            'severity': 'UNKNOWN',
            'confidence': 'INSUFFICIENT',
            'evidenceIds': [evidenceId],
            'rationale': '样本疑似加固，静态证据不足。',
            'gaps': ['hardened'],
          }
        ]
      }
    ]);
    final result = await AiAnalysisOrchestrator(
      provider: provider,
      mode: AiAnalysisMode.diff,
      comparison: const AiComparison(
        baseArtifactId: 'a',
        targetArtifactId: 'b',
      ),
    ).analyze(
      package: package,
      engineVersion: '1.0.0',
      rulesVersion: '1',
    );
    expect(result.overall.limitations, contains('sample_hardened'));
  });

  _iosDiffTests();
}

void _iosDiffTests() {
  test('iOS 重签名对比：平台落到 metadata，证书指纹作为集合差异', () async {
    final base = DiffSubject(
      fields: [
        (
          id: 'ios.profile.uuid',
          value: const FieldValue<Object?>.extracted('AAAA',
              source: FieldSource.builtinParser)
        ),
      ],
      sets: {
        'ios.certificates': const FieldValue<List<String>>.extracted(
          ['aa11'],
          source: FieldSource.builtinParser,
        ),
      },
    );
    final target = DiffSubject(
      fields: [
        (
          id: 'ios.profile.uuid',
          value: const FieldValue<Object?>.extracted('BBBB',
              source: FieldSource.builtinParser)
        ),
      ],
      sets: {
        'ios.certificates': const FieldValue<List<String>>.extracted(
          ['bb22'],
          source: FieldSource.builtinParser,
        ),
      },
    );
    final diff = diffSubjects(base, target);
    final builder = const DiffEvidenceBuilder();
    final package = builder.packageOf(
      diff,
      baseArtifactId: 'sha256-old',
      targetArtifactId: 'sha256-new',
      platform: 'ios',
      coverage: const AnalysisCoverage(entries: [
        CoverageEntry(id: 'base:ios.codesign', status: CoverageStatus.covered),
        CoverageEntry(
            id: 'target:ios.codesign', status: CoverageStatus.covered),
      ]),
    );
    expect(package.platform, 'ios');

    final ids =
        package.batches.expand((b) => b.items.map((i) => i.id)).toList();
    expect(ids, contains('ev_diff_ios_certificates_added'));
    expect(ids, contains('ev_diff_ios_profile_uuid_changed'));

    final provider = _FakeProvider([
      {
        'families': [
          {
            'id': 'integrity_tampering',
            'status': 'suspected',
            'severity': 'MEDIUM',
            'confidence': 'MEDIUM',
            'evidenceIds': ['ev_diff_ios_certificates_added'],
            'rationale': '证书指纹两侧不同，说明重签名。',
            'gaps': const <String>[],
          }
        ]
      }
    ]);
    final result = await AiAnalysisOrchestrator(
      provider: provider,
      mode: AiAnalysisMode.diff,
      comparison: const AiComparison(
        baseArtifactId: 'sha256-old',
        targetArtifactId: 'sha256-new',
      ),
    ).analyze(package: package, engineVersion: '1.0.0', rulesVersion: '1');
    expect(result.metadata.platform, 'ios');
    expect(result.families.single.id, 'integrity_tampering');
  });
}
