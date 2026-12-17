// 「带来源与状态的字段值」这套通用机制。
//
// 单独成包是因为 Android 与 iOS 两侧都要用它，而它本身**不含任何平台概念**：
// 没有 Android 组件、没有 Mach-O、没有签名细节。把它放在某一侧的包里，会让
// 另一侧被迫依赖对方 —— 这正是规范要求「与 Android 解析器解耦」要避免的。
//
// 包内只有这几样东西：
// - `FieldValue<T>` / `FieldStatus` / `FieldSource`：字段值及其解析状态与来源
// - `AnalysisDiagnostic`：解析过程中的诊断记录
// - `SignatureStatus`：受信任工具给出的签名验证结论（Android 与 iOS 共用）
// - `SecurityFinding` 等：安全检测引擎的平台中立发现项模型
// - `AsciiStrings` / `Utf8Strings` / `Utf16Strings`：二进制字符串提取
//   （Android 与 iOS 的安全扫描共用；后两者覆盖非 ASCII 字面量）

export 'src/ascii_strings.dart';
export 'src/utf8_strings.dart';
// 平台中立的中文话术词表（Android DEX / iOS Unicode 扫描共用）。
export 'src/unicode_phrases.dart';
export 'src/diagnostic.dart';
export 'src/field_value.dart';
export 'src/official_baseline.dart';
export 'src/package_seal.dart';
export 'src/utf16_strings.dart';
export 'src/security_finding.dart';
export 'src/crypto_address.dart';
export 'src/signature_status.dart';
export 'src/native_symbol_markers.dart';
export 'src/analysis_coverage.dart';
export 'src/network_deobfuscation.dart';
export 'src/network_facts.dart';
export 'src/network_endpoints.dart';
export 'src/split_consistency.dart';
export 'src/package_diff.dart';
export 'src/container_facts.dart';
export 'src/artifact_inventory.dart';
export 'src/load_graph.dart';
export 'src/crypto_theft.dart';

// V3 分析基础设施：统一组件身份与 Finding 指纹。
export 'src/v3/component.dart';
export 'src/v3/finding_fingerprint.dart';
export 'src/v3/scan_profile.dart';
export 'src/v3/vulnerability.dart';
export 'src/v3/vulnerability_matching.dart';
export 'src/v3/secret_match.dart';
export 'src/v3/secret_rules.dart';
export 'src/v3/secret_scanner.dart';

export 'src/v3/custom_rule.dart';
export 'src/v3/custom_rule_templates.dart';
export 'src/v3/sbom.dart';
export 'src/v3/spdx.dart';
export 'src/report_schema.dart';
export 'src/report_sections.dart';
