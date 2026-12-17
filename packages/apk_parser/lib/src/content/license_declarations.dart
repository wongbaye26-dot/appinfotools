// 许可证声明归一化（V3 F05）。
//
// 这里只做「清单里写了什么」的清洗与去重：不把 "Apache License, Version 2.0"
// 猜成 SPDX 标识，也不判断这些声明是否成立、是否覆盖实际使用方式。
// 界面与报告必须标明这是「检测到的声明」，不是法律结论。

class LicenseDeclarations {
  LicenseDeclarations._();

  /// 每个组件最多保留多少条声明。
  static const int maxPerComponent = 8;

  /// 单条声明的长度上限：超过这个长度的多半是整段许可证正文或描述，
  /// 不是结构化声明，直接丢弃而不是截断（截断后的字符串没有意义）。
  static const int maxLength = 160;

  /// 占位值：`UNKNOWN` / `NONE` / `NOASSERTION` 不是许可证名称。
  static const Set<String> _placeholders = {
    '',
    'unknown',
    'none',
    'n/a',
    'noassertion',
  };

  /// 清洗、去重（大小写不敏感）、限量。
  static List<String> normalize(Iterable<String> raw) {
    final out = <String>[];
    final seen = <String>{};
    for (final value in raw) {
      final cleaned = value.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (cleaned.isEmpty) continue;
      if (cleaned.length > maxLength) continue;
      final lower = cleaned.toLowerCase();
      if (_placeholders.contains(lower)) continue;
      if (!seen.add(lower)) continue;
      out.add(cleaned);
      if (out.length >= maxPerComponent) break;
    }
    return List.unmodifiable(out);
  }

  /// 从 npm `package.json` 的 `license` / `licenses` 字段提取声明。
  ///
  /// - `license`: 字符串，或旧格式 `{type: "MIT"}`；
  /// - `licenses`: 字符串或对象数组（每个对象取 `type`，缺失时取 `name`）。
  static List<String> fromNpm(Object? license, Object? licenses) {
    final raw = <String>[];
    void addEntry(Object? value) {
      if (value is String) {
        raw.add(value);
      } else if (value is Map) {
        final type = value['type'] ?? value['name'];
        if (type is String) raw.add(type);
      }
    }

    addEntry(license);
    if (licenses is List) {
      for (final item in licenses) {
        addEntry(item);
      }
    }
    return normalize(raw);
  }
}
