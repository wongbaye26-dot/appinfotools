import 'models.dart';

class EvidenceValidation {
  const EvidenceValidation(this.problems);

  final List<String> problems;

  bool get ok => problems.isEmpty;
}

/// 校验模型输出里的证据引用。
///
/// 只做「引用是否成立」，不判断结论对错 —— 结论的正确性依赖证据本身，
/// 不属于这一层能决定的事。
class EvidenceValidator {
  const EvidenceValidator();

  /// 校验单个批次：模型只能引用**这一批真正发出去**的 ID。
  ///
  /// 跨批次引用一律拒绝：模型看不到另一批的原文，引用只能是猜测。
  EvidenceValidation validateBatch({
    required EvidenceBatch batch,
    required Iterable<String> citedEvidenceIds,
    Iterable<String> citedArtifactIds = const [],
    String? responseArtifactId,
    String? responsePackageId,
  }) {
    final problems = <String>{};
    if (responseArtifactId != null &&
        responseArtifactId.isNotEmpty &&
        responseArtifactId != batch.artifactId) {
      problems.add('cross_sample:$responseArtifactId');
    }
    if (responsePackageId != null &&
        responsePackageId.isNotEmpty &&
        responsePackageId != batch.packageId) {
      problems.add('package_mismatch:$responsePackageId');
    }
    final sent = batch.ids.toSet();
    for (final id in citedEvidenceIds) {
      if (!sent.contains(id)) {
        problems.add('evidence_not_in_batch:$id');
      }
    }
    final artifacts = <String>{
      for (final item in batch.items)
        if (item.artifactId != null) item.artifactId!,
    };
    for (final id in citedArtifactIds) {
      if (!artifacts.contains(id)) {
        problems.add('artifact_not_in_batch:$id');
      }
    }
    return EvidenceValidation(problems.toList()..sort());
  }

  /// 校验整包（例如离线复核存档报告时）。
  EvidenceValidation validatePackage({
    required EvidencePackage package,
    required Iterable<String> citedEvidenceIds,
  }) {
    final problems = <String>{};
    final known = package.items.map((item) => item.id).toSet();
    for (final id in citedEvidenceIds) {
      if (!known.contains(id)) {
        problems.add('unknown_evidence:$id');
      }
    }
    return EvidenceValidation(problems.toList()..sort());
  }
}
