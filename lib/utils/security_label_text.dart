import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/gen/strings.g.dart';

/// 安全结论里「档位 / 置信度 / 敏感信息类型」的**唯一**呈现实现。
///
/// ## 为什么要收成一份
///
/// 同一套映射此前分散在五处：发现卡片、发现列表（筛选 chip）、HTML 报告、
/// Markdown 报告，以及敏感信息面板。几处之间已经漂移 —— 卡片和 HTML
/// 显示 `P1` 与本地化的置信度，Markdown 却印 `p1` / `suspected` /
/// `independentCapability`：中文报告里混进机器名，同一份发现导出成
/// Markdown 与 HTML 读起来对不上。
///
/// 这里只做**呈现**：JSON 出口（`AnalysisReport.renderJson`）仍然保留
/// 枚举名，程序按枚举名读，不受影响。
class SecurityLabelText {
  const SecurityLabelText._();

  /// 严重度徽标：`P0`…`P3` / `INFO` / `?`。
  static String severity(SecuritySeverity severity) => switch (severity) {
        SecuritySeverity.p0 => 'P0',
        SecuritySeverity.p1 => 'P1',
        SecuritySeverity.p2 => 'P2',
        SecuritySeverity.p3 => 'P3',
        SecuritySeverity.info => 'INFO',
        SecuritySeverity.unknown => '?',
      };

  /// 报告字符串口径的严重度（HTML 从 JSON 读到的就是枚举名）。
  /// 认不出的原样大写返回，不吞掉未知档位。
  static String severityByName(String raw) => switch (raw) {
        'p0' => 'P0',
        'p1' => 'P1',
        'p2' => 'P2',
        'p3' => 'P3',
        'info' => 'INFO',
        'unknown' => '?',
        final other => other.toUpperCase(),
      };

  /// 置信度文案（`security.confidence_*`），与卡片、HTML 同一套词。
  static String confidence(SecurityConfidence confidence, Translations t) =>
      switch (confidence) {
        SecurityConfidence.confirmed => t.security.confidence_confirmed,
        SecurityConfidence.suspected => t.security.confidence_suspected,
        SecurityConfidence.independentCapability =>
          t.security.confidence_capability,
        SecurityConfidence.unknown => t.security.confidence_unknown,
      };

  /// 报告字符串口径的置信度；认不出的原样返回。
  static String confidenceByName(String raw, Translations t) => switch (raw) {
        'confirmed' => t.security.confidence_confirmed,
        'suspected' => t.security.confidence_suspected,
        'independentCapability' => t.security.confidence_capability,
        'unknown' => t.security.confidence_unknown,
        final other => other,
      };

  /// 敏感信息类型（`secrets.kind_*`）。
  static String secretKind(SecretKind kind, Translations t) => switch (kind) {
        SecretKind.awsAccessKey => t.secrets.kind_aws,
        SecretKind.googleApiKey => t.secrets.kind_google,
        SecretKind.githubToken => t.secrets.kind_github,
        SecretKind.slackToken => t.secrets.kind_slack,
        SecretKind.stripeSecretKey => t.secrets.kind_stripe,
        SecretKind.privateKey => t.secrets.kind_private_key,
        SecretKind.jwt => t.secrets.kind_jwt,
        SecretKind.genericCredential => t.secrets.kind_generic,
      };
}
