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

class PypiComponent {
  final String name;
  final String version;

  /// 包内路径（证据位置）。
  final String path;

  const PypiComponent({
    required this.name,
    required this.version,
    required this.path,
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
      final rawName = headers['name'];
      final version = headers['version']?.trim();
      if (rawName == null || version == null || version.isEmpty) continue;
      final name = canonicalName(rawName);
      if (!RegExp(r'^[a-z0-9][a-z0-9-]*$').hasMatch(name)) continue;
      if (!seen.add('$name@$version')) continue;
      result.add(
        PypiComponent(name: name, version: version, path: entry.name),
      );
    }
    return result;
  }

  /// 只读头部：遇到空行就停（描述正文里可能又有 `Name:` 之类字样）。
  static Map<String, String> _parseHeaders(String text) {
    final headers = <String, String>{};
    for (final line in const LineSplitter().convert(text)) {
      if (line.trim().isEmpty) break;
      final colon = line.indexOf(':');
      if (colon <= 0) continue;
      final key = line.substring(0, colon).trim().toLowerCase();
      final value = line.substring(colon + 1).trim();
      headers.putIfAbsent(key, () => value);
    }
    return headers;
  }
}
