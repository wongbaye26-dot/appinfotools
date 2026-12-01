import 'package:ai_evidence/ai_evidence.dart';
import 'package:ai_provider/ai_provider.dart';

import 'models.dart';
import 'prompt.dart';

/// 把「证据包 + Provider」编排成一次可校验的研判。
///
/// 失败策略是**整批作废**：任何一条引用不成立、任何一句禁用结论，
/// 都让这次调用抛错而不是部分采纳 —— 半份结论最难向用户解释。
class AiAnalysisOrchestrator {
  const AiAnalysisOrchestrator({
    required this.provider,
    this.maxBatches = 6,
    this.mode = AiAnalysisMode.singlePackage,
    this.comparison,
    this.language = 'zh-Hans',
  });

  final AiProvider provider;
  final int maxBatches;
  final AiAnalysisMode mode;

  /// 对比模式下的两侧标识（`mode == singlePackage` 时必须为 null）。
  final AiComparison? comparison;

  /// 自然语言字段的产出语言。只影响 rationale / counterEvidence / gaps；
  /// 契约里的 id 与枚举永远是英文。
  final String language;

  static const _familyIds = {
    'permission_exposure',
    'sdk_privacy',
    'secrets_exposure',
    'data_exfiltration',
    'crypto_theft',
    'integrity_tampering',
  };

  static const _statuses = {
    'confirmed',
    'suspected',
    'capability_only',
    'unknown',
    'not_applicable'
  };
  static const _severities = {
    'CRITICAL',
    'HIGH',
    'MEDIUM',
    'LOW',
    'INFO',
    'UNKNOWN'
  };
  static const _confidences = {'HIGH', 'MEDIUM', 'LOW', 'INSUFFICIENT'};

  /// 这些词会把「有证据的能力」说成「确定的恶意」，按策略拒绝。
  /// 对比模式的系统提示：先说清「哪一侧是原始样本」再谈结论。
  ///
  /// 不把两侧顺序交给模型猜：加固包和原包的差异方向一旦反了，
  /// 「新增高危权限」会变成「移除了高危权限」，结论正好相反。
  String get _systemPrompt => mode == AiAnalysisMode.singlePackage
      ? aiAnalysisSystemPrompt
      : buildAiDiffSystemPrompt(
          baseArtifactId: comparison?.baseArtifactId ?? 'base',
          targetArtifactId: comparison?.targetArtifactId ?? 'target',
        );

  static const _bannedClaims = [
    'malware',
    'trojan',
    'stealer',
    'backdoor',
    'virus',
    '恶意软件',
    '木马',
    '病毒',
    '窃取',
  ];

  Future<AiAnalysisResult> analyze({
    required EvidencePackage package,
    required String engineVersion,
    required String rulesVersion,
    DateTime? now,
  }) async {
    final metadata = AiAnalysisMetadata(
      packageId: package.packageId,
      platform: package.platform,
      engineVersion: engineVersion,
      rulesVersion: rulesVersion,
      provider: provider.name,
      model: provider.model,
      generatedAt: now ?? DateTime.now().toUtc(),
    );
    final coverage = _coverageOf(package);

    if (!package.sufficiency.canAnalyze) {
      return AiAnalysisResult(
        metadata: metadata,
        coverage: coverage,
        families: const [],
        overall: AiAnalysisOverall(
          status: 'unknown',
          summary: 'Analysis refused: the evidence package is not sufficient.',
          limitations: package.sufficiency.reasons,
        ),
        refusal: AiAnalysisRefusal(
          code: mode == AiAnalysisMode.diff
              ? 'diff_evidence_insufficient'
              : 'evidence_insufficient',
          reasons: package.sufficiency.reasons,
        ),
        comparison: comparison,
      );
    }

    final batches = package.batches.take(maxBatches).toList();
    final truncatedBatches = package.batches.length - batches.length;

    final merged = <String, _Accumulator>{};
    final limitations = <String>{
      ...package.sufficiency.reasons.where((r) => r != 'no_evidence'),
      if (package.coverage.budgetExceeded) 'evidence_truncated',
      if (package.coverage.hardened) 'sample_hardened',
      if (package.coverage.encrypted) 'sample_encrypted',
      if (truncatedBatches > 0) 'batches_truncated:$truncatedBatches',
    };

    var succeeded = 0;
    var failed = 0;
    int? promptTokens;
    int? completionTokens;
    Object? firstError;

    for (final batch in batches) {
      try {
        final response = await provider.complete(
          AiRequest(
            model: provider.model,
            jsonMode: true,
            messages: [
              AiMessage(AiRole.system, _systemPrompt),
              AiMessage(
                AiRole.user,
                buildAiAnalysisUserPrompt(
                  renderEvidencePrompt(batch),
                  language: language,
                ),
              ),
            ],
          ),
        );
        promptTokens = (promptTokens ?? 0) + (response.usage.promptTokens ?? 0);
        completionTokens =
            (completionTokens ?? 0) + (response.usage.completionTokens ?? 0);
        _acceptBatch(batch: batch, json: response.json, into: merged);
        succeeded += 1;
      } on AiException catch (error) {
        failed += 1;
        firstError ??= error;
        limitations.add('batch_failed:${batch.index}');
      }
    }

    if (succeeded == 0) {
      throw AiAnalysisException(
        'provider_error',
        '所有批次都失败，没有可采纳的结论',
        problems: [if (firstError != null) firstError.toString()],
        cause: firstError,
      );
    }

    final families = [
      for (final entry in merged.values)
        AiFamilyAssessment(
          id: entry.id,
          status: entry.status,
          severity: entry.severity,
          confidence: entry.confidence,
          rationale: entry.rationales.join('\n---\n'),
          evidenceIds: entry.evidenceIds.toList()..sort(),
          counterEvidence: entry.counterEvidence.join('\n'),
          gaps: entry.gaps.toList()..sort(),
        ),
    ];

    final highestSeverity = families.map((f) => f.severity).fold<String>(
          'UNKNOWN',
          (current, next) =>
              _severityRank(next) > _severityRank(current) ? next : current,
        );
    final overallStatus = families.map((f) => f.status).fold<String>(
          'unknown',
          (current, next) =>
              _statusRank(next) > _statusRank(current) ? next : current,
        );

    // 报告要能列出「引用了哪些证据」，而模型只回 id。
    // 这里把已发送批次的条目摊平成索引（去重），供 Markdown 附录使用。
    final evidenceRefs = <String, AiEvidenceRef>{};
    for (final batch in batches) {
      for (final item in batch.items) {
        evidenceRefs[item.id] = AiEvidenceRef(
          id: item.id,
          kind: item.kind.name,
          summary: item.summary,
          artifactId: item.artifactId,
        );
      }
    }

    return AiAnalysisResult(
      metadata: metadata,
      coverage: coverage,
      families: families,
      overall: AiAnalysisOverall(
        status: overallStatus,
        summary:
            '${families.length} family assessments from $succeeded evidence batches; '
            'highest severity $highestSeverity. Static evidence only.',
        limitations: limitations.toList()..sort(),
      ),
      batchesSucceeded: succeeded,
      batchesFailed: failed,
      promptTokens: promptTokens,
      completionTokens: completionTokens,
      comparison: comparison,
      evidence: evidenceRefs.values.toList(),
    );
  }

  void _acceptBatch({
    required EvidenceBatch batch,
    required Map<String, Object?>? json,
    required Map<String, _Accumulator> into,
  }) {
    if (json == null) {
      throw const AiAnalysisException('model_output_invalid', '模型没有返回 JSON 对象');
    }
    final families = json['families'];
    if (families is! List) {
      throw const AiAnalysisException('model_output_invalid', '缺少 families 数组');
    }

    final problems = <String>[];
    final parsed = <AiFamilyAssessment>[];
    for (var i = 0; i < families.length; i++) {
      final raw = families[i];
      if (raw is! Map<String, Object?>) {
        problems.add('families[$i]: 不是对象');
        continue;
      }
      final id = raw['id'];
      if (id is! String || !_familyIds.contains(id)) {
        problems.add('families[$i].id 非法：$id');
        continue;
      }
      final status = raw['status'];
      final severity = raw['severity'];
      final confidence = raw['confidence'];
      final rationale = raw['rationale'];
      if (status is! String || !_statuses.contains(status)) {
        problems.add('families[$i].status 非法：$status');
        continue;
      }
      if (severity is! String || !_severities.contains(severity)) {
        problems.add('families[$i].severity 非法：$severity');
        continue;
      }
      if (confidence is! String || !_confidences.contains(confidence)) {
        problems.add('families[$i].confidence 非法：$confidence');
        continue;
      }
      if (rationale is! String || rationale.trim().isEmpty) {
        problems.add('families[$i].rationale 为空');
        continue;
      }
      final evidenceIds = <String>[];
      final rawIds = raw['evidenceIds'];
      if (rawIds is List) {
        for (final value in rawIds) {
          if (value is String) evidenceIds.add(value);
        }
      }
      final counter = raw['counterEvidence'];
      final gaps = <String>[];
      final rawGaps = raw['gaps'];
      if (rawGaps is List) {
        for (final value in rawGaps) {
          if (value is String) gaps.add(value);
        }
      }
      parsed.add(AiFamilyAssessment(
        id: id,
        status: status,
        severity: severity,
        confidence: confidence,
        rationale: rationale,
        evidenceIds: evidenceIds,
        counterEvidence: counter is String ? counter : '',
        gaps: gaps,
      ));
    }

    if (problems.isNotEmpty) {
      throw AiAnalysisException('model_output_invalid', '模型输出不符合契约',
          problems: problems);
    }

    final allCited = [
      for (final family in parsed) ...family.evidenceIds,
    ];
    final validation = const EvidenceValidator().validateBatch(
      batch: batch,
      citedEvidenceIds: allCited,
    );
    if (!validation.ok) {
      throw AiAnalysisException(
        'evidence_violation',
        '模型引用了本批次不存在的证据',
        problems: validation.problems,
      );
    }

    for (final family in parsed) {
      final text = '${family.rationale} ${family.counterEvidence}';
      final hit = _bannedClaims.firstWhere(
        (word) => text.toLowerCase().contains(word),
        orElse: () => '',
      );
      if (hit.isNotEmpty) {
        throw AiAnalysisException(
          'policy_violation',
          '模型使用了禁止的定性用词：$hit',
          problems: [family.id],
        );
      }
    }

    for (final family in parsed) {
      final accumulator =
          into.putIfAbsent(family.id, () => _Accumulator(family.id));
      accumulator.absorb(family);
    }
  }

  List<AiCoverageDimension> _coverageOf(EvidencePackage package) {
    final dimensions = <AiCoverageDimension>[
      for (final id in package.coverage.covered)
        AiCoverageDimension(id, 'covered'),
      for (final id in package.coverage.partial)
        AiCoverageDimension(id, 'partial'),
      for (final id in package.coverage.missing)
        AiCoverageDimension(id, 'notCovered'),
      for (final id in package.coverage.notScanned)
        AiCoverageDimension(id, 'notScanned'),
      for (final id in package.coverage.failed)
        AiCoverageDimension(id, 'failed'),
    ];
    dimensions.sort((a, b) => a.id.compareTo(b.id));
    return dimensions;
  }

  static int _severityRank(String value) =>
      const {
        'UNKNOWN': 0,
        'INFO': 1,
        'LOW': 2,
        'MEDIUM': 3,
        'HIGH': 4,
        'CRITICAL': 5,
      }[value] ??
      0;

  static int _statusRank(String value) =>
      const {
        'not_applicable': 0,
        'unknown': 1,
        'capability_only': 2,
        'suspected': 3,
        'confirmed': 4,
      }[value] ??
      0;

  static int _confidenceRank(String value) =>
      const {
        'INSUFFICIENT': 0,
        'LOW': 1,
        'MEDIUM': 2,
        'HIGH': 3,
      }[value] ??
      0;
}

class _Accumulator {
  _Accumulator(this.id);

  final String id;
  var status = 'not_applicable';
  var severity = 'UNKNOWN';
  // 合并取“最保守”，从最高档开始比较，否则 INSUFFICIENT 恒胜出。
  var confidence = 'HIGH';
  final evidenceIds = <String>{};
  final rationales = <String>[];
  final counterEvidence = <String>[];
  final gaps = <String>{};

  void absorb(AiFamilyAssessment family) {
    if (AiAnalysisOrchestrator._statusRank(family.status) >
        AiAnalysisOrchestrator._statusRank(status)) {
      status = family.status;
    }
    if (AiAnalysisOrchestrator._severityRank(family.severity) >
        AiAnalysisOrchestrator._severityRank(severity)) {
      severity = family.severity;
    }
    // 置信度取**最保守**的一批：两批里有一批证据不足，合并后不能升格。
    if (AiAnalysisOrchestrator._confidenceRank(family.confidence) <
        AiAnalysisOrchestrator._confidenceRank(confidence)) {
      confidence = family.confidence;
    }
    evidenceIds.addAll(family.evidenceIds);
    rationales.add(family.rationale);
    if (family.counterEvidence.isNotEmpty) {
      counterEvidence.add(family.counterEvidence);
    }
    gaps.addAll(family.gaps);
  }
}
