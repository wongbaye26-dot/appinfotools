import 'package:analysis_model/analysis_model.dart';

/// 一条触发门禁的发现项。
class CliGateViolation {
  final String ruleId;
  final String severity;
  final String fingerprint;

  /// `new` = 基线里没有；`escalated` = 基线里有但等级更高。
  final String kind;

  const CliGateViolation({
    required this.ruleId,
    required this.severity,
    required this.fingerprint,
    required this.kind,
  });
}

/// `--fail-on` 的判定结果。
class CliGateResult {
  /// 是否有新增或升级到阈值以上的发现。
  final bool failed;

  /// 没有产出安全分析（例如 AAB）：**不能当成通过**。
  final bool unavailable;

  final List<CliGateViolation> violations;
  final String? message;

  const CliGateResult({
    required this.failed,
    this.unavailable = false,
    this.violations = const [],
    this.message,
  });
}

/// CLI 门禁：`--fail-on` 与 `--baseline` 的纯逻辑。
///
/// 语义刻意与 `SecuritySeverity` 一致：
/// - 阈值 `p0` / `p1` / `p2` / `p3` 只统计风险档位（`unknown` 不是「低风险」）；
/// - 阈值 `any` 统计所有发现项（含 `info` / `unknown`）。
///
/// 有基线时，只把**基线里没有的指纹**或**等级变高的同一指纹**算作违规。
/// 指纹与 GUI 的处置 / 差异使用同一个 [FindingFingerprint]，不含归档路径与行号。
class CliGate {
  CliGate._();

  /// 分析成功但门禁未通过的退出码，与 1（分析失败）/ 2（用法错误）区分。
  static const int exitCode = 3;

  static const Set<String> thresholds = {'p0', 'p1', 'p2', 'p3', 'any'};

  static const Map<String, int> _thresholdRank = {
    'p0': 0,
    'p1': 1,
    'p2': 2,
    'p3': 3,
  };

  static bool isSupportedThreshold(String value) => thresholds.contains(value);

  static int? _rank(String severity) => switch (severity) {
    'p0' => 0,
    'p1' => 1,
    'p2' => 2,
    'p3' => 3,
    'info' => 4,
    'unknown' => 5,
    _ => null,
  };

  static bool _meetsThreshold(String severity, String threshold) {
    final rank = _rank(severity);
    if (rank == null) return false;
    if (threshold == 'any') return true;
    final limit = _thresholdRank[threshold];
    return limit != null && rank <= limit;
  }

  /// 从 CLI JSON / GUI 对齐报告里取 findings；没有 `security` 时返回 null。
  static List<Map<String, dynamic>>? findingsOf(Map<String, dynamic> json) {
    final security = json['security'];
    if (security is! Map) return null;
    final findings = security['findings'];
    if (findings is! List) return null;
    return [
      for (final item in findings)
        if (item is Map) item.cast<String, dynamic>(),
    ];
  }

  /// 取一条发现项的稳定指纹；旧基线没有 `fingerprint` 字段时现场推导。
  static String fingerprintOf(Map<String, dynamic> finding, String platform) {
    final existing = finding['fingerprint'];
    if (existing is String && existing.isNotEmpty) return existing;
    final evidence = finding['evidence'];
    String? location;
    String? value;
    if (evidence is List && evidence.isNotEmpty && evidence.first is Map) {
      final first = (evidence.first as Map).cast<String, dynamic>();
      location = (first['locationCode'] ?? first['location'])?.toString();
      value = first['detailCode']?.toString();
    }
    return FindingFingerprint.of(
      ruleId: (finding['ruleId'] ?? '').toString(),
      platform: platform,
      location: location,
      value: value,
    );
  }

  /// 解析基线里的 `fingerprint -> 最严重等级排名`。
  ///
  /// 基线格式与 CLI 默认 JSON 一致（或 GUI 对齐报告）。找不到 `security.findings`
  /// 时抛 [FormatException] —— 基线读不懂不能静默当成「没有基线」。
  static Map<String, int> baselineRanks(
    Map<String, dynamic> baselineJson, {
    String platform = 'android',
  }) {
    final findings = findingsOf(baselineJson);
    if (findings == null) {
      throw const FormatException('基线文件缺少 security.findings');
    }
    final out = <String, int>{};
    for (final finding in findings) {
      final fp = fingerprintOf(finding, platform);
      final rank = _rank((finding['severity'] ?? '').toString()) ?? 5;
      final previous = out[fp];
      if (previous == null || rank < previous) out[fp] = rank;
    }
    return out;
  }

  static CliGateResult evaluate(
    Map<String, dynamic> json, {
    required String failOn,
    Map<String, dynamic>? baselineJson,
  }) {
    final findings = findingsOf(json);
    if (findings == null) {
      return const CliGateResult(
        failed: true,
        unavailable: true,
        message: '本次分析没有产出安全发现（security 缺失），门禁无法判定',
      );
    }
    final platform = (json['platform'] ?? 'android').toString();
    final baseline = baselineJson == null
        ? null
        : baselineRanks(baselineJson, platform: platform);

    final violations = <CliGateViolation>[];
    for (final finding in findings) {
      final severity = (finding['severity'] ?? '').toString();
      if (!_meetsThreshold(severity, failOn)) continue;
      final fp = fingerprintOf(finding, platform);
      final rank = _rank(severity) ?? 5;
      if (baseline == null) {
        violations.add(
          CliGateViolation(
            ruleId: (finding['ruleId'] ?? '').toString(),
            severity: severity,
            fingerprint: fp,
            kind: 'new',
          ),
        );
        continue;
      }
      final previous = baseline[fp];
      if (previous == null) {
        violations.add(
          CliGateViolation(
            ruleId: (finding['ruleId'] ?? '').toString(),
            severity: severity,
            fingerprint: fp,
            kind: 'new',
          ),
        );
      } else if (rank < previous) {
        violations.add(
          CliGateViolation(
            ruleId: (finding['ruleId'] ?? '').toString(),
            severity: severity,
            fingerprint: fp,
            kind: 'escalated',
          ),
        );
      }
    }

    final failed = violations.isNotEmpty;
    final message = failed
        ? '门禁失败：${violations.length} 条发现达到 $failOn 阈值'
              '${baseline == null ? '' : '（相对基线为新增或升级）'}'
        : null;
    return CliGateResult(
      failed: failed,
      violations: violations,
      message: message,
    );
  }
}
