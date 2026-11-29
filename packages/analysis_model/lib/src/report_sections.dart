/// 报告 JSON 里各分节的序列化。
///
/// 放在 model 包里是因为它们的入参全是 model 类型，且**不含文案**：CLI 与 GUI
/// 需要同一份结构，分开写迟早会漂（见 `docs/plans/V3_REPORT_JSON_SHARED_PLAN.md`）。
/// 只搬运字段，不做判定 —— 哪一项算"已提取"由引擎决定，这里不重算。
library;

import 'analysis_coverage.dart';
import 'artifact_inventory.dart';
import 'crypto_theft.dart';
import 'load_graph.dart';
import 'official_baseline.dart';
import 'package_seal.dart';
import 'security_finding.dart';

Map<String, dynamic> evidenceJson(SecurityEvidence evidence) => {
      'id': evidence.evidenceId,
      'source': evidence.source.name,
      'location': evidence.location,
      'detail': evidence.detail,
      'locationCode': evidence.locationCode,
      'detailCode': evidence.detailCode,
    };

Map<String, dynamic> cryptoTheftJson(CryptoTheftAssessment assessment) => {
      'id': assessment.id,
      'level': assessment.level.name,
      'primaryTechnique': assessment.primaryTechnique?.name,
      'chain': [
        for (final entry in assessment.chain)
          {
            'technique': entry.technique.name,
            'stage': entry.stage.code,
            'signalId': entry.signalId,
            'strength': entry.strength.name,
            'supported': entry.supported,
            'ruleIds': entry.ruleIds,
            'evidence': [
              for (final ev in entry.evidence) evidenceJson(ev),
            ],
            'noteCodes': entry.noteCodes,
          },
      ],
      'missing': [
        for (final missing in assessment.missing)
          {
            'stage': missing.stage.code,
            'whyCode': missing.whyCode,
            'args': missing.args,
          },
      ],
      'confidence': assessment.confidence.name,
      'severity': assessment.severity.name,
      'score': assessment.score,
      'scoringVersion': assessment.scoringVersion,
      'baselineEntryId': assessment.baselineEntryId,
    };

Map<String, dynamic> baselineJson(BaselineMatch baseline) => {
      'status': baseline.status.name,
      'dbVersion': baseline.dbVersion,
      'entryId': baseline.entryId,
      'packageId': baseline.packageId,
      'expectedFingerprintPrefixes': baseline.expectedFingerprintPrefixes,
      'actualFingerprintPrefixes': baseline.actualFingerprintPrefixes,
      'noteCodes': baseline.noteCodes,
    };

Map<String, dynamic> artifactInventoryJson(ArtifactInventory inventory) => {
      'entries': [
        for (final entry in inventory.entries)
          {
            'path': entry.path,
            'kind': entry.kind.name,
            'origin': entry.origin.name,
            'sizeBytes': entry.sizeBytes,
            'arch': entry.arch,
            'sha256': entry.sha256,
            'contentScanned': entry.contentScanned,
            'skipCode': entry.skipCode,
            'suspicionCodes': entry.suspicionCodes,
          },
      ],
      'totalEntries': inventory.totalEntries,
      'inventoriedEntries': inventory.inventoriedEntries,
      'entriesComplete': inventory.entriesComplete,
      'skippedCodes': inventory.skippedCodes,
    };

Map<String, dynamic> loadGraphJson(LoadGraph graph) => {
      'nodes': [
        for (final node in graph.nodes)
          {
            'id': node.id,
            'kind': node.kind.name,
            'resolvedPath': node.resolvedPath,
            'presentInPackage': node.presentInPackage,
          },
      ],
      'edges': [
        for (final edge in graph.edges)
          {
            'fromId': edge.fromId,
            'toId': edge.toId,
            'kind': edge.kind.name,
            'source': edge.source.name,
            'location': edge.location,
          },
      ],
      'danglingEdgeIds': graph.danglingEdgeIds,
      'complete': graph.complete,
    };

Map<String, dynamic> sealJson(SealCheck seal) => {
      'scheme': seal.scheme,
      'state': seal.state.name,
      'entriesChecked': seal.entriesChecked,
      'entriesTotal': seal.entriesTotal,
      'checks': [
        for (final check in seal.checks)
          {
            'path': check.path,
            'state': check.state.name,
            'algorithm': check.algorithm,
            'expectedDigestPrefix': check.expectedDigestPrefix,
            'actualDigestPrefix': check.actualDigestPrefix,
          },
      ],
      'signatureVerified': seal.signatureVerified,
      'noteCodes': seal.noteCodes,
    };

/// 报告里的 `findings[]`。
///
/// 一条 finding 同时给「人读文本」（`finding`/`recommendation`，英文回退）与
/// 「稳定 code」（`messageCode` 等）—— 消费方读 code 做判断，读文本做展示，
/// 不必从翻译后的句子里反推规则。
List<Map<String, dynamic>> findingsJson(SecurityAnalysisResult? security) => [
      if (security != null)
        for (final f in security.findings)
          {
            'ruleId': f.ruleId,
            'platform': f.platform.name,
            'category': f.category.name,
            'severity': f.severity.name,
            'confidence': f.confidence.name,
            'finding': f.finding,
            'evidenceIds': f.evidenceIds,
            'evidence': [
              for (final e in f.evidence) evidenceJson(e),
            ],
            'dataSource': f.dataSource,
            'dataTransform': f.dataTransform,
            'dataSink': f.dataSink,
            'relationship': f.relationship,
            'limitation': f.limitation,
            'messageCode': f.messageCode,
            'recommendationCode': f.recommendationCode,
            'relationshipCode': f.relationshipCode,
            'limitationCode': f.limitationCode,
            'recommendation': f.recommendation,
          },
    ];

/// 报告里的 `coverage`。
///
/// 三个键的语义必须分开：
/// - `hasGaps`：`null` 的 security（本次没做分析）给 **true**，因为「没查」
///   不等于「没缺口」；
/// - `entries`：逐维度的结构化状态（稳定 id + 可判定 status）；
/// - `limitations`：引擎给出的英文回退句子，仅供人读，程序请用 `entries`。
Map<String, dynamic> coverageJson(SecurityAnalysisResult? security) => {
      'hasGaps': security?.hasActualGaps ?? true,
      'entries': [
        for (final entry
            in security?.coverage.entries ?? const <CoverageEntry>[])
          {
            'id': entry.id,
            'status': entry.status.name,
            'covered': entry.covered,
            'limit': entry.limit,
            'noteCode': entry.noteCode,
            'noteArgs': entry.noteArgs,
            'note': entry.note,
          },
      ],
      'limitations': security?.limitations.map((l) => l.fallback).toList() ??
          const <String>[],
    };
