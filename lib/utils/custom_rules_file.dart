import 'dart:convert';

import 'package:analysis_model/analysis_model.dart';

/// 自定义规则文件的读写。
///
/// 文件是**可交换**的：一条规则只要 id/name/pattern 合法就能被别的机器导入，
/// 因此格式带 schema 版本号，方便以后加字段时仍然可读。
///
/// 解析采取「尽量保留」策略：单条规则坏掉只跳过它，并把它为什么坏告诉调用方；
/// 整份文件不是 JSON 才整体失败 —— 这与扫描器的 `skippedRules` 语义一致。
class CustomRulesFile {
  CustomRulesFile._();

  static const String schema = 'appinfotool.custom-rules.v1';

  /// 序列化为可读 JSON（2 空格缩进）。
  static String encode(List<CustomRule> rules, {DateTime? exportedAt}) {
    final encoder = const JsonEncoder.withIndent('  ');
    return '${encoder.convert({
          'schema': schema,
          'exportedAt':
              (exportedAt ?? DateTime.now().toUtc()).toIso8601String(),
          'rules': [for (final rule in rules) rule.toJson()],
        })}\n';
  }
}

/// 一次导入的结果。
class CustomRulesImport {
  /// 通过校验、可写入配置的规则（同 id 后者覆盖前者）。
  final List<CustomRule> rules;

  /// 被跳过的规则及原因；为空表示整份文件都可用。
  final List<String> skipped;

  /// 文件里的规则总数（含被跳过的）。
  final int total;

  const CustomRulesImport({
    required this.rules,
    required this.skipped,
    required this.total,
  });

  bool get isEmpty => rules.isEmpty;
}

/// 文件格式错误（不是 JSON、缺 `rules` 数组等）。
class CustomRulesFormatException implements Exception {
  final String message;
  const CustomRulesFormatException(this.message);

  @override
  String toString() => message;
}

/// 解析一份规则文件。
///
/// 兼容两种输入：带 `{schema, rules}` 的对象，以及裸的规则数组 —— 后者是
/// 用户手写时最自然的形态，没必要因为少了外壳就拒绝。
CustomRulesImport parseCustomRules(String text) {
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException catch (e) {
    throw CustomRulesFormatException('不是合法的 JSON：${e.message}');
  }

  final List<Object?> rawRules;
  if (decoded is List) {
    rawRules = decoded;
  } else if (decoded is Map<String, dynamic>) {
    final rules = decoded['rules'];
    if (rules is! List) {
      throw const CustomRulesFormatException('JSON 对象里没有 rules 数组');
    }
    rawRules = rules;
  } else {
    throw const CustomRulesFormatException('顶层必须是对象或数组');
  }

  if (rawRules.isEmpty) {
    throw const CustomRulesFormatException('文件里没有任何规则');
  }

  final byId = <String, CustomRule>{};
  final skipped = <String>[];
  for (var index = 0; index < rawRules.length; index++) {
    final raw = rawRules[index];
    if (raw is! Map) {
      skipped.add('第 ${index + 1} 项不是对象');
      continue;
    }
    final json = Map<String, dynamic>.from(raw);
    // `CustomRule.fromJson` 遇到不认识的 kind 会回落到 `filePath`；导入时
    // 这样做等于把「未知类型」猜成 glob，可能匹配出完全无关的结果。
    // 文件是外来输入，宁可跳过并说明原因。
    final rawKind = json['kind'];
    if (rawKind is String && CustomRuleKind.fromId(rawKind) == null) {
      skipped.add('第 ${index + 1} 项：未知的 kind（$rawKind）');
      continue;
    }
    final rule = CustomRule.fromJson(json);
    try {
      rule.validate();
    } on CustomRuleException catch (e) {
      // 同一份文件里可能同时有合法与非法规则；报出第几条更利于用户定位。
      skipped.add('第 ${index + 1} 项：${e.message}');
      continue;
    }
    byId[rule.id] = rule;
  }

  return CustomRulesImport(
    rules: byId.values.toList(),
    skipped: skipped,
    total: rawRules.length,
  );
}

/// 把导入的规则并进现有列表：同 id 覆盖，新 id 追加，其余保持原顺序。
List<CustomRule> mergeCustomRules(
  List<CustomRule> existing,
  List<CustomRule> imported,
) {
  final importedById = {for (final rule in imported) rule.id: rule};
  final merged = <CustomRule>[
    for (final rule in existing) importedById.remove(rule.id) ?? rule,
  ];
  merged.addAll(importedById.values);
  return merged;
}
