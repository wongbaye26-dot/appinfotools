// 发现项的稳定身份（V3 F06）。
//
// 处置（误报 / 接受 / 暂不修）必须能跨会话命中同一条结论。这里把
// `(platform, ruleId, 首条证据的位置, 首条证据的稳定 code)` 喂给
// `FindingFingerprint`，刻意**不含**归档路径与行号：同一应用的新版本
// 换了文件名，处置仍然应当命中。

import 'package:analysis_model/analysis_model.dart';

class FindingIdentity {
  /// 单条发现的指纹。
  ///
  /// [evidenceLocation] / [evidenceCode] 由调用方从 `finding.evidence` 取：
  /// 证据为空（理论上不该出现）时指纹只由 ruleId 决定，仍然稳定。
  static String of(SecurityFinding finding) {
    final evidence = finding.evidence.isEmpty ? null : finding.evidence.first;
    return FindingFingerprint.of(
      ruleId: finding.ruleId,
      platform: finding.platform.name,
      location: evidence?.locationCode ?? evidence?.location,
      // detailCode 是稳定的语义 id；detail 是给人读的文案，可能随本地化改。
      value: evidence?.detailCode,
    );
  }

  static Map<String, SecurityFinding> index(List<SecurityFinding> findings) => {
        for (final finding in findings) of(finding): finding,
      };
}
