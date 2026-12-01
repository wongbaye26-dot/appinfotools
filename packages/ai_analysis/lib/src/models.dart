/// AI 研判结果的数据模型。形状对齐 `ai-report-1`（见
/// `.agents/skills/appinfotool-security-report/references/output-schema.json`）。
library;

class AiFamilyAssessment {
  const AiFamilyAssessment({
    required this.id,
    required this.status,
    required this.severity,
    required this.confidence,
    required this.rationale,
    this.evidenceIds = const [],
    this.counterEvidence = '',
    this.gaps = const [],
  });

  /// 六族 id：permission_exposure、sdk_privacy、secrets_exposure、
  /// data_exfiltration、crypto_theft、integrity_tampering。
  final String id;

  /// confirmed / suspected / capability_only / unknown / not_applicable。
  final String status;

  /// CRITICAL / HIGH / MEDIUM / LOW / INFO / UNKNOWN。
  final String severity;

  /// HIGH / MEDIUM / LOW / INSUFFICIENT。
  final String confidence;

  final String rationale;
  final List<String> evidenceIds;
  final String counterEvidence;
  final List<String> gaps;

  Map<String, Object?> toJson() => {
        'id': id,
        'status': status,
        'severity': severity,
        'confidence': confidence,
        'evidenceIds': evidenceIds,
        'rationale': rationale,
        if (counterEvidence.isNotEmpty) 'counterEvidence': counterEvidence,
        if (gaps.isNotEmpty) 'gaps': gaps,
      };
}

/// 一条被发送给模型的证据引用。只存渲染报告需要的字段：
/// 完整 payload 可能含脱敏后的密钥摘要，报告里不该出现。
class AiEvidenceRef {
  const AiEvidenceRef({
    required this.id,
    required this.kind,
    required this.summary,
    this.artifactId,
  });

  final String id;
  final String kind;
  final String summary;
  final String? artifactId;

  Map<String, Object?> toJson() => {
        'id': id,
        'kind': kind,
        'summary': summary,
        if (artifactId != null) 'artifactId': artifactId,
      };
}

class AiAnalysisMetadata {
  const AiAnalysisMetadata({
    required this.packageId,
    required this.platform,
    required this.engineVersion,
    required this.rulesVersion,
    required this.provider,
    required this.model,
    required this.generatedAt,
  });

  final String packageId;
  final String platform;
  final String engineVersion;
  final String rulesVersion;
  final String provider;
  final String model;
  final DateTime generatedAt;

  Map<String, Object?> toJson() => {
        'packageId': packageId,
        'platform': platform,
        'engineVersion': engineVersion,
        'rulesVersion': rulesVersion,
        'provider': provider,
        'model': model,
        'generatedAt': generatedAt.toUtc().toIso8601String(),
      };
}

class AiCoverageDimension {
  const AiCoverageDimension(this.id, this.status);

  final String id;
  final String status;

  Map<String, Object?> toJson() => {'id': id, 'status': status};
}

class AiAnalysisOverall {
  const AiAnalysisOverall({
    required this.status,
    required this.summary,
    this.limitations = const [],
  });

  final String status;
  final String summary;
  final List<String> limitations;

  Map<String, Object?> toJson() => {
        'status': status,
        'summary': summary,
        if (limitations.isNotEmpty) 'limitations': limitations,
      };
}

class AiAnalysisRefusal {
  const AiAnalysisRefusal({required this.code, this.reasons = const []});

  final String code;
  final List<String> reasons;

  Map<String, Object?> toJson() => {'code': code, 'reasons': reasons};
}

/// 本次研判是单包还是双包对比。
enum AiAnalysisMode { singlePackage, diff }

/// 对比模式的两侧标识。顺序固定为 base（原始）→ target（可能被加固/重签）。
class AiComparison {
  const AiComparison({
    required this.baseArtifactId,
    required this.targetArtifactId,
    this.baseLabel,
    this.targetLabel,
  });

  final String baseArtifactId;
  final String targetArtifactId;
  final String? baseLabel;
  final String? targetLabel;

  Map<String, Object?> toJson() => {
        'baseArtifactId': baseArtifactId,
        'targetArtifactId': targetArtifactId,
        if (baseLabel != null) 'baseLabel': baseLabel,
        if (targetLabel != null) 'targetLabel': targetLabel,
      };
}

class AiAnalysisResult {
  const AiAnalysisResult({
    required this.metadata,
    required this.coverage,
    required this.families,
    required this.overall,
    this.refusal,
    this.batchesSucceeded = 0,
    this.batchesFailed = 0,
    this.promptTokens,
    this.completionTokens,
    this.comparison,
    this.evidence = const [],
  });

  final AiAnalysisMetadata metadata;
  final List<AiCoverageDimension> coverage;
  final List<AiFamilyAssessment> families;
  final AiAnalysisOverall overall;
  final AiAnalysisRefusal? refusal;
  final int batchesSucceeded;
  final int batchesFailed;
  final int? promptTokens;
  final int? completionTokens;

  /// 对比模式下两侧的标识（单包模式为 null）。
  final AiComparison? comparison;

  /// 本次实际发送给模型的证据（去重）。报告里的证据附录来自这里。
  final List<AiEvidenceRef> evidence;

  bool get refused => refusal != null;

  /// 只输出 `ai-report-1` 契约里的键。
  ///
  /// 为什么把 `execution`/`refusal` 挪出去：契约是 `additionalProperties:
  /// false`，混进去会让任何按契约校验的消费方（GUI、CLI、第三方）直接判非法。
  /// 执行统计属于本工具的内部记录，不该污染报告形状。
  Map<String, Object?> toJson() => {
        'schemaVersion': 'ai-report-1',
        'metadata': metadata.toJson(),
        'coverage': {
          'dimensions': [for (final d in coverage) d.toJson()]
        },
        'families': [for (final f in families) f.toJson()],
        'overall': overall.toJson(),
      };

  /// 报告 + 执行统计（日志、历史记录、排障用）。
  Map<String, Object?> toJsonWithExecution() => {
        ...toJson(),
        if (refusal != null) 'refusal': refusal!.toJson(),
        if (comparison != null) 'comparison': comparison!.toJson(),
        if (evidence.isNotEmpty)
          'evidence': [for (final e in evidence) e.toJson()],
        'execution': {
          'batchesSucceeded': batchesSucceeded,
          'batchesFailed': batchesFailed,
          if (promptTokens != null) 'promptTokens': promptTokens,
          if (completionTokens != null) 'completionTokens': completionTokens,
        },
      };
}

/// 编排层自己的失败（不是 Provider 的传输错误）。
///
/// 一旦发现「模型说了证据里没有的东西」，必须整批作废：
/// 放行一半结论比拒绝更难解释。
class AiAnalysisException implements Exception {
  const AiAnalysisException(this.code, this.message,
      {this.problems = const [], this.cause});

  /// `evidence_insufficient` / `model_output_invalid` / `evidence_violation` /
  /// `policy_violation` / `provider_error`。
  final String code;
  final String message;
  final List<String> problems;
  final Object? cause;

  @override
  String toString() => 'AiAnalysisException($code): $message';
}
