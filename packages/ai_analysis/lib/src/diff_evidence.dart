/// 双包对比的证据构造：把 `PackageDiff` 的集合/字段差异折成可引用证据。
///
/// 与单包证据的关键差别：每一条证据都必须能回答「**哪一侧变了**」。
/// 因此 ID 里同时带方向（added/removed/changed）与集合 id，payload 里成对
/// 写出 base/target —— 模型引用 `ev_diff_permission_added` 时，读者能落回
/// 具体的差异行，而不是一句「有变化」。
library;

import 'package:ai_evidence/ai_evidence.dart';
import 'package:analysis_model/analysis_model.dart';

/// 把一份 [PackageDiff] 折成证据候选条目。
///
/// 设计取舍：
/// - **集合按维度聚合成一条证据**，而不是每个成员一条。加固包一次可能新增
///   几十个原生库，逐条会让预算在第一个维度就烧光，模型反而看不到权限变化。
///   成员最多列出 [maxMembersPerSet] 个，其余只给计数（payload.truncated）。
/// - **字段逐条列出**：字段差异通常只有个位数，且每条都值得单独引用。
/// - `comparable == false` 的集合不产出证据，也**不产出**「无变化」的假证据：
///   它进 `unknownSets`，由编排层写进限制项。
class DiffEvidenceBuilder {
  const DiffEvidenceBuilder({this.maxMembersPerSet = 12});

  final int maxMembersPerSet;

  /// 对比模式打包：`hardened` 只作为限制项，不作为拒绝理由。
  ///
  /// 因为「target 疑似加固」是这次对比要解释的对象本身；它没有可读字符串
  /// 不等于两侧的清单差异不可信。
  EvidencePackage packageOf(
    PackageDiff diff, {
    required String baseArtifactId,
    required String targetArtifactId,
    required AnalysisCoverage coverage,
    String platform = 'android',
    bool targetHardened = false,
    bool targetEncrypted = false,
  }) {
    final items = candidates(
      diff,
      baseArtifactId: baseArtifactId,
      targetArtifactId: targetArtifactId,
    );
    return const EvidencePackageBuilder().packCandidates(
      artifactId: 'diff:$baseArtifactId->$targetArtifactId',
      platform: platform,
      coverage: coverage,
      candidates: items,
      hardened: targetHardened,
      encrypted: targetEncrypted,
      requireDynamicWhenHardened: false,
    );
  }

  List<EvidenceItem> candidates(
    PackageDiff diff, {
    required String baseArtifactId,
    required String targetArtifactId,
  }) {
    final items = <EvidenceItem>[];

    for (final set in diff.sets) {
      if (!set.comparable) {
        // 「两侧没都读到」不能读成「没变化」，也不能读成「对方新增」。
        // 单独出一条 unknown 证据，让模型只能写「无法判断」。
        items.add(EvidenceItem(
          id: 'ev_diff_${_slug(set.id)}_unknown',
          kind: _kindForSet(set.id),
          summary: '${set.id} 无法比较：至少一侧未读到',
          payload: {
            'dimension': set.id,
            'direction': 'unknown',
            'baseArtifactId': baseArtifactId,
            'targetArtifactId': targetArtifactId,
            'comparable': false,
          },
          artifactId: targetArtifactId,
        ));
        continue;
      }
      if (set.added.isEmpty && set.removed.isEmpty) continue;
      items.add(EvidenceItem(
        id: 'ev_diff_${_slug(set.id)}_added',
        kind: _kindForSet(set.id),
        summary:
            '${set.id} 新增 ${set.added.length} 项、移除 ${set.removed.length} 项',
        payload: {
          'dimension': set.id,
          'direction': 'added_or_removed',
          'baseArtifactId': baseArtifactId,
          'targetArtifactId': targetArtifactId,
          'added': set.added.take(maxMembersPerSet).toList(),
          'removed': set.removed.take(maxMembersPerSet).toList(),
          'addedTotal': set.added.length,
          'removedTotal': set.removed.length,
          'truncated': set.added.length > maxMembersPerSet ||
              set.removed.length > maxMembersPerSet,
        },
        artifactId: targetArtifactId,
        truncated: set.added.length > maxMembersPerSet ||
            set.removed.length > maxMembersPerSet,
      ));
    }

    for (final field in diff.fields) {
      if (field.kind == DiffKind.same || field.kind == DiffKind.unknown) {
        continue;
      }
      items.add(EvidenceItem(
        id: 'ev_diff_${_slug(field.id)}_${field.kind.name}',
        kind: EvidenceKind.other,
        summary: '${field.id} ${_kindLabel(field.kind)}',
        payload: {
          'field': field.id,
          'direction': field.kind.name,
          'baseArtifactId': baseArtifactId,
          'targetArtifactId': targetArtifactId,
          'base': _render(field.left),
          'target': _render(field.right),
          'baseStatus': field.left.status.name,
          'targetStatus': field.right.status.name,
        },
        artifactId: targetArtifactId,
      ));
    }

    return items;
  }

  /// 两侧都「没读到」的维度：单独报出，不能并进「无变化」。
  List<String> unknownSets(PackageDiff diff) => [
        for (final set in diff.sets)
          if (!set.comparable) set.id,
      ];

  static String _slug(String value) =>
      value.replaceAll(RegExp('[^A-Za-z0-9]+'), '_');

  static String _kindLabel(DiffKind kind) => switch (kind) {
        DiffKind.added => '新增',
        DiffKind.removed => '移除',
        DiffKind.changed => '变更',
        DiffKind.same => '相同',
        DiffKind.unknown => '无法比较',
      };

  static String _render(FieldValue<Object?> value) {
    final v = value.value;
    if (v == null) return value.status.name;
    if (v is List) return v.take(12).join(', ');
    return v.toString();
  }

  static EvidenceKind _kindForSet(String id) {
    final lower = id.toLowerCase();
    if (lower.contains('permission')) return EvidenceKind.permission;
    if (lower.contains('component') || lower.contains('activity')) {
      return EvidenceKind.component;
    }
    if (lower.contains('native') || lower.contains('library')) {
      return EvidenceKind.nativeSymbol;
    }
    if (lower.contains('domain') || lower.contains('network')) {
      return EvidenceKind.network;
    }
    return EvidenceKind.other;
  }
}
