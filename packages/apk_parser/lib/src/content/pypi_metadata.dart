// PyPI 坐标提取（V3 F08 扩展）：从包内的 dist-info / egg-info 元数据读
// Name/Version。
//
// 证据来源是 Python 打包工具自己写的 METADATA / PKG-INFO（RFC 822 风格头部），
// 多见于用 Chaquopy、BeeWare、Kivy 打包的应用。只认这种结构化文件，不靠
// 字符串搜索猜包名 —— 猜出来的坐标会把漏洞匹配变成假阳性。
//
// 没有版本号、头部损坏、名字不合 PEP 503 的条目不产坐标。

import 'dart:convert';

import 'package:archive/archive.dart';

import 'license_declarations.dart';

class PypiComponent {
  final String name;
  final String version;

  /// 包内路径（证据位置）。
  final String path;

  /// `License-Expression` / `License` 头部与 `Classifier: License ::`
  /// 声明的许可证原文（已清洗去重）。
  ///
  /// 空列表表示元数据里没有声明，不是「无许可证」。声明不等于法律结论。
  final List<String> licenses;

  const PypiComponent({
    required this.name,
    required this.version,
    required this.path,
    this.licenses = const [],
  });

  String get purl => 'pkg:pypi/$name';

  String get display => '$name@$version';
}

class PypiPackageReader {
  PypiPackageReader._();

  /// 单份元数据上限：正常几 KB，超大文件基本不是元数据。
  static const int maxEntryBytes = 256 * 1024;

  /// 一次最多读多少份（防止把整个 site-packages 展开）。
  static const int maxEntries = 50;

  /// PEP 503 规范化：小写，`.`/`_`/连续 `-` 折叠成单个 `-`。
  static String canonicalName(String raw) =>
      raw.trim().toLowerCase().replaceAll(RegExp(r'[-_.]+'), '-');

  static bool _looksLikeMetadata(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.dist-info/metadata')) return true;
    if (lower.endsWith('pkg-info')) return true;
    return lower.endsWith('.egg-info/metadata');
  }

  static List<PypiComponent> read(Archive archive) {
    final result = <PypiComponent>[];
    final seen = <String>{};
    for (final entry in archive.files) {
      if (!entry.isFile) continue;
      if (!_looksLikeMetadata(entry.name)) continue;
      if (entry.size <= 0 || entry.size > maxEntryBytes) continue;
      if (result.length >= maxEntries) break;
      final text =
          utf8.decode(entry.content as List<int>, allowMalformed: true);
      final headers = _parseHeaders(text);
      final rawName = _first(headers, 'name');
      final version = _first(headers, 'version')?.trim();
      if (rawName == null || version == null || version.isEmpty) continue;
      final name = canonicalName(rawName);
      if (!RegExp(r'^[a-z0-9][a-z0-9-]*$').hasMatch(name)) continue;
      if (!seen.add('$name@$version')) continue;
      result.add(
        PypiComponent(
          name: name,
          version: version,
          path: entry.name,
          licenses: _licensesFrom(headers),
        ),
      );
    }
    return result;
  }

  static String? _first(Map<String, List<String>> headers, String key) {
    final values = headers[key];
    return (values == null || values.isEmpty) ? null : values.first;
  }

  /// 许可证声明来源（按优先级收集，最终由 [LicenseDeclarations] 去重）：
  /// 1. PEP 639 `License-Expression`（结构化 SPDX 表达式）；
  /// 2. 传统 `License` 头部（过长 / UNKNOWN 会被丢弃）；
  /// 3. `Classifier: License :: …` 的最后一段（如 `MIT License`）。
  static List<String> _licensesFrom(Map<String, List<String>> headers) {
    final raw = <String>[];
    final expressions = headers['license-expression'];
    if (expressions != null) raw.addAll(expressions);
    final licenses = headers['license'];
    if (licenses != null) raw.addAll(licenses);
    final classifiers = headers['classifier'];
    if (classifiers != null) {
      for (final classifier in classifiers) {
        final lower = classifier.toLowerCase();
        if (!lower.startsWith('license ::')) continue;
        final parts = classifier
            .split('::')
            .map((part) => part.trim())
            .where((part) => part.isNotEmpty)
            .toList();
        if (parts.length >= 2) raw.add(parts.last);
      }
    }
    return LicenseDeclarations.normalize(raw);
  }

  /// 只读头部：遇到空行就停（描述正文里可能又有 `Name:` 之类字样）。
  ///
  /// 保留重复头（`Classifier` 会出现多次），按出现顺序存储。
  static Map<String, List<String>> _parseHeaders(String text) {
    final headers = <String, List<String>>{};
    for (final line in const LineSplitter().convert(text)) {
      if (line.trim().isEmpty) break;
      final colon = line.indexOf(':');
      if (colon <= 0) continue;
      final key = line.substring(0, colon).trim().toLowerCase();
      final value = line.substring(colon + 1).trim();
      headers.putIfAbsent(key, () => []).add(value);
    }
    return headers;
  }
}
