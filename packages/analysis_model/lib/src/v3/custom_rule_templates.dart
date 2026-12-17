// 预置自定义规则模板（V3 F10 补充：规则模板库）。
//
// 之前只有空白的自定义规则编辑器：用户要自己从零写 glob / 正则。这里提供
// 一组**声明式**模板（仍然走 `CustomRule.validate()`，不执行代码），设置页
// 可浏览并一键加入当前扫描配置；模板只是起点，用户加入后仍可编辑 / 停用。
//
// id 固定带 `tpl-` 前缀，与用户手写规则区分；重复加入同一模板按 id 覆盖，
// 不会产生重复规则。名称与说明的本地化在界面层按 [id] 映射（见
// `lib/widgets/rule_template_dialog.dart`），这里只留英文兜底。

import 'custom_rule.dart';
import '../security_finding.dart';

class CustomRuleTemplate {
  /// 稳定的模板 id（不含 `tpl-` 前缀）。
  final String id;

  final CustomRuleKind kind;
  final String pattern;
  final SecuritySeverity severity;
  final SecurityCategory category;

  /// 英文兜底名称 / 说明（界面会用当前语言覆盖）。
  final String defaultName;
  final String defaultDescription;

  const CustomRuleTemplate({
    required this.id,
    required this.kind,
    required this.pattern,
    required this.severity,
    required this.category,
    required this.defaultName,
    required this.defaultDescription,
  });

  /// 生成的规则 id：`tpl-<id>`。
  String get ruleId => 'tpl-$id';

  /// 转成可写入扫描配置的 [CustomRule]。
  ///
  /// [name] / [description] 传入当前语言文案；不传则用英文兜底。
  CustomRule toRule({String? name, String? description}) => CustomRule(
        id: ruleId,
        name: name ?? defaultName,
        description: description ?? defaultDescription,
        kind: kind,
        pattern: pattern,
        severity: severity,
        category: category,
        enabled: true,
      );
}

class CustomRuleTemplates {
  CustomRuleTemplates._();

  /// 预置模板。每条都必须是合法规则（测试逐条 `validate()`）。
  static const List<CustomRuleTemplate> all = [
    CustomRuleTemplate(
      id: 'cleartext_http',
      kind: CustomRuleKind.textContent,
      pattern: r'http://[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}',
      severity: SecuritySeverity.p2,
      category: SecurityCategory.network,
      defaultName: 'Cleartext HTTP URL in text',
      defaultDescription:
          'Finds plain http:// URLs in package text entries; check whether '
          'they are reachable at runtime or only documentation.',
    ),
    CustomRuleTemplate(
      id: 'plaintext_ip_url',
      kind: CustomRuleKind.textContent,
      pattern: r'https?://(?:\d{1,3}\.){3}\d{1,3}',
      severity: SecuritySeverity.p3,
      category: SecurityCategory.network,
      defaultName: 'Hardcoded IP address URL',
      defaultDescription:
          'Finds http(s) URLs pointing at a bare IPv4 address; review whether '
          'it is a test endpoint or an unencrypted backend.',
    ),
    CustomRuleTemplate(
      id: 'js_bridge',
      kind: CustomRuleKind.textContent,
      pattern: 'addJavascriptInterface',
      severity: SecuritySeverity.p2,
      category: SecurityCategory.backgroundTask,
      defaultName: 'WebView JavaScript bridge',
      defaultDescription:
          'Finds text entries mentioning addJavascriptInterface; check the '
          'WebView content source and exposed methods.',
    ),
    CustomRuleTemplate(
      id: 'pem_asset',
      kind: CustomRuleKind.filePath,
      pattern: 'assets/*.pem',
      severity: SecuritySeverity.p3,
      category: SecurityCategory.cryptoAsset,
      defaultName: 'PEM file under assets',
      defaultDescription:
          'Finds .pem files bundled under assets; confirm whether they are '
          'public certificates or private key material.',
    ),
    CustomRuleTemplate(
      id: 'keystore_asset',
      kind: CustomRuleKind.filePath,
      pattern: 'assets/*.jks',
      severity: SecuritySeverity.p3,
      category: SecurityCategory.cryptoAsset,
      defaultName: 'Java keystore under assets',
      defaultDescription:
          'Finds .jks keystores bundled under assets; confirm whether they '
          'are debug/test keystores or contain release keys.',
    ),
    CustomRuleTemplate(
      id: 'sqlite_asset',
      kind: CustomRuleKind.filePath,
      pattern: 'assets/*.db',
      severity: SecuritySeverity.p3,
      category: SecurityCategory.deviceData,
      defaultName: 'SQLite database under assets',
      defaultDescription:
          'Finds .db files bundled under assets; check whether they contain '
          'sample data or user data.',
    ),
    CustomRuleTemplate(
      id: 'native_crypto',
      kind: CustomRuleKind.nativeLibrary,
      pattern: 'lib/*/libcrypto*.so',
      severity: SecuritySeverity.p3,
      category: SecurityCategory.cryptoAsset,
      defaultName: 'Bundled libcrypto native library',
      defaultDescription:
          'Finds OpenSSL-style libcrypto shared objects; confirm the version '
          'and why the library is bundled directly.',
    ),
    CustomRuleTemplate(
      id: 'fine_location',
      kind: CustomRuleKind.permission,
      pattern: 'ACCESS_FINE_LOCATION',
      severity: SecuritySeverity.p3,
      category: SecurityCategory.deviceData,
      defaultName: 'Fine location permission',
      defaultDescription:
          'Finds ACCESS_FINE_LOCATION declarations; review whether precise '
          'location is needed for the core feature.',
    ),
  ];

  static CustomRuleTemplate? byId(String id) {
    for (final template in all) {
      if (template.id == id) return template;
    }
    return null;
  }
}
