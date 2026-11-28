import '../security_finding.dart';

/// 自定义规则的匹配对象。
///
/// 刻意只做「包内的静态事实」：文件路径、文本内容、权限名、原生库名。
/// 不做代码模式匹配 —— 正则匹配 DEX 指令流的误报率会高到无法使用，
/// 而误报多了等于没有信号（与敏感 API 目录同样的取舍）。
enum CustomRuleKind {
  filePath('file_path', '文件路径（glob）'),
  textContent('text_content', '文本内容（正则）'),
  permission('permission', '权限名（完全匹配）'),
  nativeLibrary('native_library', '原生库名（glob）'),
  ;

  const CustomRuleKind(this.id, this.label);

  final String id;

  /// 规则编辑界面的说明。规则文件里存的是 [id]。
  final String label;

  static CustomRuleKind? fromId(String? id) {
    for (final kind in values) {
      if (kind.id == id) return kind;
    }
    return null;
  }
}

/// 一条用户自定义规则。
///
/// 与内置规则一样产出 [SecurityFinding]：`ruleId` 前缀 `CUSTOM-`，便于
/// 与内置规则区分（导出的报告里一眼看得出「这条是你自己加的」）。
class CustomRule {
  /// 规则 id（用户可读，同时进 `ruleId` 的后半段）。
  final String id;

  final String name;

  /// 说明「为什么这条规则值得关注」。可为空。
  final String description;

  final CustomRuleKind kind;

  /// glob（`*`/`?`）或正则；[CustomRuleKind.permission] 时为权名。
  final String pattern;

  final SecuritySeverity severity;

  final SecurityCategory category;

  /// 是否启用。规则文件里保留禁用项，避免用户删掉再想加回来。
  final bool enabled;

  const CustomRule({
    required this.id,
    required this.name,
    required this.kind,
    required this.pattern,
    this.description = '',
    this.severity = SecuritySeverity.info,
    this.category = SecurityCategory.other,
    this.enabled = true,
  });

  String get findingRuleId => 'CUSTOM-$id';

  /// 校验：id/name/pattern 都不能为空，正则必须能编译。
  ///
  /// 抛 [CustomRuleException] 而不是返回 null —— 导入一份坏规则时，
  /// 调用方需要知道**哪一条**、**为什么**，而不是「导入失败」。
  void validate() {
    final issues = <String>[];
    if (id.trim().isEmpty) issues.add('id 不能为空');
    if (name.trim().isEmpty) issues.add('name 不能为空');
    if (pattern.trim().isEmpty) issues.add('pattern 不能为空');
    if (kind == CustomRuleKind.textContent && pattern.isNotEmpty) {
      try {
        RegExp(pattern);
      } on FormatException catch (e) {
        issues.add('正则无法编译：${e.message}');
      }
    }
    if (kind == CustomRuleKind.filePath && !pattern.contains('*')) {
      // 不含通配符的 glob 也能用（等价于精确匹配），这里不报错。
    }
    if (issues.isNotEmpty) {
      throw CustomRuleException('规则 $id 无效：${issues.join('；')}');
    }
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'kind': kind.id,
        'pattern': pattern,
        'severity': severity.name,
        'category': category.name,
        'enabled': enabled,
      };

  /// 容错解析：未知 kind/severity/category 回落到安全默认值，不抛错。
  ///
  /// 规则文件可能来自更高版本（新增了 [CustomRuleKind]）；把未知项当作
  /// 「不支持、跳过」比整份配置读不出来更好。调用方通过 [validate] 决定
  /// 是否采用。
  static CustomRule fromJson(Map<String, dynamic> json) {
    final kind = CustomRuleKind.fromId(json['kind'] as String?) ??
        CustomRuleKind.filePath;
    return CustomRule(
      id: (json['id'] as String?)?.trim() ?? '',
      name: (json['name'] as String?)?.trim() ?? '',
      description: (json['description'] as String?) ?? '',
      kind: kind,
      pattern: (json['pattern'] as String?) ?? '',
      severity: _severityByName(json['severity']),
      category: _categoryByName(json['category']),
      enabled: json['enabled'] as bool? ?? true,
    );
  }

  static SecuritySeverity _severityByName(Object? value) {
    for (final severity in SecuritySeverity.values) {
      if (severity.name == value) return severity;
    }
    return SecuritySeverity.info;
  }

  static SecurityCategory _categoryByName(Object? value) {
    for (final category in SecurityCategory.values) {
      if (category.name == value) return category;
    }
    return SecurityCategory.other;
  }
}

class CustomRuleException implements Exception {
  const CustomRuleException(this.message);

  final String message;

  @override
  String toString() => message;
}
