import 'dart:convert';

import 'package:analysis_model/analysis_model.dart';
import 'package:crypto/crypto.dart';

import 'models.dart';

/// 把一次静态分析的产物折成「模型可引用」的证据包。
///
/// 选择顺序是刻意的：先放便宜且信息密度高的（密钥、规则证据），再放网络线索，
/// 最后才是逐文件清单 —— 预算被截断时，丢掉清单的代价远小于丢掉一条凭据。
class EvidencePackageBuilder {
  const EvidencePackageBuilder({
    this.maxTokens = 6000,
    this.maxItems = 240,
    this.maxBatchTokens = 3000,
    this.maxPayloadChars = 800,
    this.requireDynamicWhenHardened = true,
  });

  final int maxTokens;
  final int maxItems;
  final int maxBatchTokens;
  final int maxPayloadChars;

  /// 疑似加固但没有任何动态证据时是否直接拒绝（见 `_sufficiency`）。
  /// 对比模式传 false：加固本身是要解释的对象，不是拒绝理由。
  final bool requireDynamicWhenHardened;

  EvidencePackage build({
    required String artifactId,
    required String platform,
    required AnalysisCoverage coverage,
    SecurityAnalysisResult? security,
    List<SecretMatch> secrets = const [],
    List<ArtifactEntry> artifacts = const [],
    bool hardened = false,
    bool encrypted = false,

    /// 调用方已经整理好的证据（例如 iOS 注入动态库的能力画像）。
    ///
    /// 单独开这个口子，而不是把 dylib 扫描塞进 `security.findings`：能力
    /// 画像要的是「这个文件有什么原语」，不是一条定性结论；把它做成发现项
    /// 会让「没有钱包原语」这种阴性事实从证据里消失，模型就只能猜。
    Iterable<EvidenceItem> extraItems = const [],
    DateTime? now,
  }) {
    final candidates = <EvidenceItem>[
      // 调用方显式给的证据优先：动态库能力画像这类条目只有一两条，
      // 放到最后会被预算裁掉——而它恰好是「这个库能做什么」的唯一直答。
      ...extraItems,
      ..._fromSecrets(secrets),
      if (security != null) ..._fromFindings(security),
      if (security?.network != null) ..._fromNetwork(security!.network),
      ..._fromArtifacts(artifacts),
    ];
    return packCandidates(
      artifactId: artifactId,
      platform: platform,
      coverage: coverage,
      candidates: candidates,
      hardened: hardened,
      encrypted: encrypted,
      requireDynamicWhenHardened: requireDynamicWhenHardened,
      now: now,
    );
  }

  /// 用调用方给的证据条目打包（对差异分析等「不是安全发现」的来源）。
  ///
  /// 预算、去重、覆盖映射与拒绝规则与 [build] 完全一致 —— 两种入口若各自
  /// 实现一遍，迟早会出现「单包拒绝、对比放行」这种口径分叉。
  EvidencePackage packCandidates({
    required String artifactId,
    required String platform,
    required AnalysisCoverage coverage,
    required List<EvidenceItem> candidates,
    bool hardened = false,
    bool encrypted = false,
    bool requireDynamicWhenHardened = true,
    DateTime? now,
  }) {
    final seen = <String>{};
    final unique = <EvidenceItem>[];
    var duplicates = 0;
    for (final item in candidates) {
      if (!seen.add(item.id)) {
        duplicates += 1;
        continue;
      }
      unique.add(item);
    }

    final selected = <EvidenceItem>[];
    var tokens = 0;
    var omitted = 0;
    var budgetExceeded = false;
    for (final item in unique) {
      if (selected.length >= maxItems ||
          tokens + item.estimatedTokens > maxTokens) {
        omitted += 1;
        budgetExceeded = true;
        continue;
      }
      selected.add(item);
      tokens += item.estimatedTokens;
    }

    final evidenceCoverage = EvidenceCoverage(
      covered: [
        for (final e in coverage.entries)
          if (e.status == CoverageStatus.covered) e.id
      ],
      partial: [
        for (final e in coverage.entries)
          if (e.status == CoverageStatus.partial) e.id
      ],
      missing: [
        for (final e in coverage.entries)
          if (e.status == CoverageStatus.notCovered) e.id,
      ],
      notScanned: [
        for (final e in coverage.entries)
          if (e.status == CoverageStatus.notScanned) e.id,
      ],
      failed: [
        for (final e in coverage.entries)
          if (e.status == CoverageStatus.failed) e.id
      ],
      hardened: hardened,
      encrypted: encrypted,
      budgetExceeded: budgetExceeded,
      notes: [
        if (duplicates > 0) 'deduplicated:$duplicates',
        if (omitted > 0) 'omitted:$omitted',
      ],
    );

    final packageId = _packageId(artifactId, platform, selected);
    final batches = _batch(packageId, artifactId, selected, evidenceCoverage);
    final sufficiency = _sufficiency(
      items: selected,
      coverage: evidenceCoverage,
      hardened: hardened,
      requireDynamicWhenHardened: requireDynamicWhenHardened,
      omitted: omitted,
    );

    return EvidencePackage(
      packageId: packageId,
      artifactId: artifactId,
      platform: platform,
      generatedAt: now ?? DateTime.now().toUtc(),
      items: selected,
      batches: batches,
      coverage: evidenceCoverage,
      sufficiency: sufficiency,
      omittedItems: omitted,
      skippedSecrets: 0,
    );
  }

  Iterable<EvidenceItem> _fromSecrets(List<SecretMatch> secrets) sync* {
    for (final secret in secrets) {
      // 明文永不进入证据包：redactedValue 由扫描器生成，这里再兜一层。
      yield EvidenceItem(
        id: secret.id,
        kind: EvidenceKind.secret,
        summary: '${secret.kind.name} at ${secret.location}',
        payload: {
          'ruleId': secret.ruleId,
          'kind': secret.kind.name,
          'confidence': secret.confidence.name,
          'redactedValue': secret.redactedValue,
          'valueSha256': secret.valueSha256,
          'location': secret.location,
          'context': secret.contextRedacted,
          'extractorId': secret.extractorId,
        },
        level: RedactionLevel.secret,
      );
    }
  }

  Iterable<EvidenceItem> _fromFindings(SecurityAnalysisResult security) sync* {
    for (final finding in security.findings) {
      for (final evidence in finding.evidence) {
        yield EvidenceItem(
          id: evidence.evidenceId,
          kind: _kindOf(evidence.source),
          summary: '${finding.ruleId}: ${_clip(evidence.location, 120)}',
          payload: {
            'ruleId': finding.ruleId,
            'category': finding.category.name,
            'severity': finding.severity.name,
            'source': evidence.source.name,
            'location': _clip(evidence.location, 200),
            if (evidence.detail.isNotEmpty)
              'detail': _clip(evidence.detail, maxPayloadChars),
          },
          level: RedactionLevel.internal,
          truncated: evidence.detail.length > maxPayloadChars,
        );
      }
    }
  }

  Iterable<EvidenceItem> _fromNetwork(NetworkFacts network) sync* {
    for (final domain in network.domains.take(40)) {
      yield EvidenceItem(
        id: 'net:domain:$domain',
        kind: EvidenceKind.network,
        summary: 'network domain $domain',
        payload: {'domain': domain},
      );
    }
    for (final ip in network.ips.take(20)) {
      yield EvidenceItem(
        id: 'net:ip:$ip',
        kind: EvidenceKind.network,
        summary: 'network ip $ip',
        payload: {'ip': ip},
      );
    }
  }

  Iterable<EvidenceItem> _fromArtifacts(List<ArtifactEntry> artifacts) sync* {
    final limit = maxItems ~/ 3;
    for (final entry in artifacts.take(limit)) {
      yield EvidenceItem(
        id: entry.stableId,
        kind: EvidenceKind.artifact,
        summary: '${entry.kind.name} ${entry.path} (${entry.sizeBytes} B)',
        payload: {
          'path': entry.path,
          'size': entry.sizeBytes,
          'kind': entry.kind.name
        },
        artifactId: entry.stableId,
      );
    }
  }

  EvidenceKind _kindOf(SecurityEvidenceSource source) => switch (source) {
        SecurityEvidenceSource.manifest => EvidenceKind.manifest,
        SecurityEvidenceSource.infoPlist => EvidenceKind.manifest,
        SecurityEvidenceSource.privacyInfo => EvidenceKind.manifest,
        SecurityEvidenceSource.dexString => EvidenceKind.dexString,
        SecurityEvidenceSource.dexMethodReference => EvidenceKind.dexMethod,
        SecurityEvidenceSource.nativeSymbol => EvidenceKind.nativeSymbol,
        SecurityEvidenceSource.sealDigest => EvidenceKind.seal,
        SecurityEvidenceSource.loadGraph => EvidenceKind.loadEdge,
        _ => EvidenceKind.other,
      };

  List<EvidenceBatch> _batch(
    String packageId,
    String artifactId,
    List<EvidenceItem> items,
    EvidenceCoverage coverage,
  ) {
    final groups = <List<EvidenceItem>>[];
    var current = <EvidenceItem>[];
    var tokens = 0;
    for (final item in items) {
      if (current.isNotEmpty &&
          tokens + item.estimatedTokens > maxBatchTokens) {
        groups.add(current);
        current = <EvidenceItem>[];
        tokens = 0;
      }
      current.add(item);
      tokens += item.estimatedTokens;
    }
    if (current.isNotEmpty) groups.add(current);
    if (groups.isEmpty) groups.add(const []);
    return [
      for (var i = 0; i < groups.length; i++)
        EvidenceBatch(
          packageId: packageId,
          artifactId: artifactId,
          index: i,
          total: groups.length,
          items: groups[i],
          coverage: coverage,
        ),
    ];
  }

  EvidenceSufficiency _sufficiency({
    required List<EvidenceItem> items,
    required EvidenceCoverage coverage,
    required bool hardened,
    required bool requireDynamicWhenHardened,
    required int omitted,
  }) {
    final reasons = <String>[];
    if (items.isEmpty) reasons.add('no_evidence');
    if (coverage.failed.isNotEmpty) reasons.add('coverage_failed');
    if (coverage.notScanned.isNotEmpty) reasons.add('coverage_not_scanned');
    if (coverage.budgetExceeded && items.length < 3) {
      reasons.add('budget_too_small');
    }
    final hasDynamicEvidence = items.any(
      (item) =>
          item.kind == EvidenceKind.dexString ||
          item.kind == EvidenceKind.dexMethod ||
          item.kind == EvidenceKind.nativeSymbol ||
          item.kind == EvidenceKind.seal,
    );
    // 对比模式下「target 疑似加固」本身就是待解释的事实，不能因此拒绝：
    // 加固包常常没有可读的 DEX 字符串，而两侧的清单/权限差异仍然可信。
    if (hardened && requireDynamicWhenHardened && !hasDynamicEvidence) {
      reasons.add('hardened_without_static_evidence');
    }
    if (omitted > 0) reasons.add('evidence_truncated');
    return EvidenceSufficiency(
      canAnalyze: items.isNotEmpty &&
          !reasons.contains('hardened_without_static_evidence'),
      reasons: reasons,
    );
  }

  static String _clip(String value, int max) =>
      value.length <= max ? value : '${value.substring(0, max)}…';

  static String _packageId(
      String artifactId, String platform, List<EvidenceItem> items) {
    final ids = items.map((item) => item.id).toList()..sort();
    final digest =
        sha256.convert(utf8.encode('$artifactId|$platform|${ids.join(",")}'));
    return 'evpkg_${digest.toString().substring(0, 16)}';
  }
}
