/// 报告 JSON 里各分节的序列化。
///
/// 放在 model 包里是因为它们的入参全是 model 类型，且**不含文案**：CLI 与 GUI
/// 需要同一份结构，分开写迟早会漂（见 `docs/plans/V3_REPORT_JSON_SHARED_PLAN.md`）。
/// 只搬运字段，不做判定 —— 哪一项算"已提取"由引擎决定，这里不重算。
library;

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
