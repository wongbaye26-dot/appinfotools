/// 证据包的模型。序列化形状必须稳定：它会被写进任务存档与报告。
library;

enum RedactionLevel {
  /// 样本里的公开声明（清单、权限、组件名）。
  public,

  /// 内部结构细节（DEX 字符串、路径、网络端点）。可发给用户配置的模型。
  internal,

  /// 可能含用户数据或可识别信息，发送前需用户确认。
  sensitive,

  /// 密钥/凭据。**永远只发脱敏值**。
  secret,
}

enum EvidenceKind {
  manifest,
  permission,
  component,
  nativeSymbol,
  dexString,
  dexMethod,
  network,
  secret,
  artifact,
  seal,
  loadEdge,
  other,
}

class EvidenceItem {
  const EvidenceItem({
    required this.id,
    required this.kind,
    required this.summary,
    this.payload,
    this.level = RedactionLevel.internal,
    this.artifactId,
    this.truncated = false,
  });

  final String id;
  final EvidenceKind kind;

  /// 一句话说明，已脱敏、已截断。
  final String summary;

  /// 结构化细节（同样已脱敏）。只允许 JSON 可序列化类型。
  final Object? payload;
  final RedactionLevel level;
  final String? artifactId;

  /// 原始内容超过上限被截断；模型不能据此断言「只有这些」。
  final bool truncated;

  int get estimatedTokens => (summary.length + _payloadLength() + 24) ~/ 4;

  int _payloadLength() {
    final value = payload;
    if (value == null) return 0;
    return value.toString().length;
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'kind': kind.name,
        'summary': summary,
        if (payload != null) 'payload': payload,
        'redaction': level.name,
        if (artifactId != null) 'artifactId': artifactId,
        if (truncated) 'truncated': true,
      };
}

class EvidenceCoverage {
  const EvidenceCoverage({
    this.covered = const [],
    this.partial = const [],
    this.missing = const [],
    this.notScanned = const [],
    this.failed = const [],
    this.hardened = false,
    this.encrypted = false,
    this.budgetExceeded = false,
    this.notes = const [],
  });

  /// 维度 id（`android.manifest`、`android.dex.strings` …）。
  final List<String> covered;
  final List<String> partial;
  final List<String> missing;
  final List<String> notScanned;
  final List<String> failed;
  final bool hardened;
  final bool encrypted;
  final bool budgetExceeded;
  final List<String> notes;

  Map<String, Object?> toJson() => {
        'covered': covered,
        'partial': partial,
        'missing': missing,
        'notScanned': notScanned,
        'failed': failed,
        'hardened': hardened,
        'encrypted': encrypted,
        'budgetExceeded': budgetExceeded,
        if (notes.isNotEmpty) 'notes': notes,
      };
}

class EvidenceSufficiency {
  const EvidenceSufficiency(
      {required this.canAnalyze, this.reasons = const []});

  final bool canAnalyze;

  /// 稳定 code，例如 `no_evidence`、`dynamic_evidence_missing`。
  final List<String> reasons;

  Map<String, Object?> toJson() => {
        'canAnalyze': canAnalyze,
        'reasons': reasons,
      };
}

class EvidenceBatch {
  const EvidenceBatch({
    required this.packageId,
    required this.artifactId,
    required this.index,
    required this.total,
    required this.items,
    required this.coverage,
  });

  final String packageId;
  final String artifactId;
  final int index;
  final int total;
  final List<EvidenceItem> items;
  final EvidenceCoverage coverage;

  Iterable<String> get ids => items.map((item) => item.id);

  int get estimatedTokens =>
      items.fold(0, (sum, item) => sum + item.estimatedTokens);

  Map<String, Object?> toJson() => {
        'packageId': packageId,
        'artifactId': artifactId,
        'batch': index,
        'totalBatches': total,
        'evidence': [for (final item in items) item.toJson()],
        'coverage': coverage.toJson(),
      };
}

class EvidencePackage {
  const EvidencePackage({
    required this.packageId,
    required this.artifactId,
    required this.platform,
    required this.generatedAt,
    required this.items,
    required this.batches,
    required this.coverage,
    required this.sufficiency,
    this.omittedItems = 0,
    this.skippedSecrets = 0,
  });

  /// 一次打包的 id（`evpkg_<sha 前 16>`），用于校验跨包引用。
  final String packageId;

  /// 样本身份：sha256（没有时为空串，校验器会拒绝跨样本引用）。
  final String artifactId;
  final String platform;
  final DateTime generatedAt;
  final List<EvidenceItem> items;
  final List<EvidenceBatch> batches;
  final EvidenceCoverage coverage;
  final EvidenceSufficiency sufficiency;
  final int omittedItems;

  /// 因超出预算/规则被跳过的密钥条数；跳过了多少必须让读者看见。
  final int skippedSecrets;

  int get estimatedTokens =>
      items.fold(0, (sum, item) => sum + item.estimatedTokens);

  EvidenceItem? itemById(String id) {
    for (final item in items) {
      if (item.id == id) return item;
    }
    return null;
  }

  Map<String, Object?> toJson() => {
        'packageId': packageId,
        'artifactId': artifactId,
        'platform': platform,
        'generatedAt': generatedAt.toUtc().toIso8601String(),
        'itemCount': items.length,
        if (omittedItems > 0) 'omittedItems': omittedItems,
        if (skippedSecrets > 0) 'skippedSecrets': skippedSecrets,
        'estimatedTokens': estimatedTokens,
        'coverage': coverage.toJson(),
        'sufficiency': sufficiency.toJson(),
        'batches': [for (final b in batches) b.toJson()],
      };
}
