// npm 坐标提取（V3 F08 扩展）：从包内 `package.json` 读 name/version。
//
// 只认**包内真实存在的清单文件**：React Native / Cordova / Electron 类应用
// 常把 `package.json` 打进 assets，这是可核对的证据；靠字符串搜索猜包名版本
// 会把「提到过」当成「依赖了」。
//
// 没有版本号的清单不产出坐标 —— 猜一个版本会让漏洞匹配从「未知」变成假阳性。

import 'dart:convert';

import 'package:archive/archive.dart';

import 'license_declarations.dart';

/// 包内 `package.json` 里的一个 npm 依赖坐标。
class NpmComponent {
  final String name;
  final String version;

  /// 包内路径（证据位置）。
  final String path;

  /// `license` / `licenses` 字段声明的许可证原文（已清洗去重）。
  ///
  /// 空列表表示清单里没有声明，不是「无许可证」。声明不等于法律结论。
  final List<String> licenses;

  const NpmComponent({
    required this.name,
    required this.version,
    required this.path,
    this.licenses = const [],
  });

  /// 不含版本的 purl（匹配库索引用的键）。
  ///
  /// scoped 包 `@scope/name` 按 PURL 规范编码成 `%40scope/name`；
  /// 有些 OSV 数据直接写 `@scope/name`，所以 [puris] 同时给两种写法。
  String get purl =>
      'pkg:npm/${name.startsWith('@') ? '%40${name.substring(1)}' : name}';

  List<String> get puris => [
        purl,
        if (name.startsWith('@')) 'pkg:npm/$name',
      ];

  String get display => '$name@$version';
}

class NpmPackageReader {
  NpmPackageReader._();

  /// 单条清单上限：`package.json` 正常几 KB，超过这个大小基本不是清单。
  static const int maxEntryBytes = 256 * 1024;

  /// 一次最多读多少份清单（防止 node_modules 整个被打包进来）。
  static const int maxEntries = 50;

  static final RegExp _namePattern = RegExp(
    r'^(@[a-z0-9\-~][a-z0-9\-._~]*/)?[a-z0-9\-~][a-z0-9\-._~]*$',
    caseSensitive: false,
  );

  static List<NpmComponent> read(Archive archive) {
    final result = <NpmComponent>[];
    final seen = <String>{};
    for (final entry in archive.files) {
      if (!entry.isFile) continue;
      final lower = entry.name.toLowerCase();
      if (!lower.endsWith('package.json')) continue;
      if (entry.size <= 0 || entry.size > maxEntryBytes) continue;
      if (result.length >= maxEntries) break;
      final text =
          utf8.decode(entry.content as List<int>, allowMalformed: true);
      final Object? decoded;
      try {
        decoded = jsonDecode(text);
      } catch (_) {
        continue;
      }
      if (decoded is! Map) continue;
      final name = decoded['name'];
      final version = decoded['version'];
      if (name is! String || version is! String) continue;
      final trimmedName = name.trim().toLowerCase();
      final trimmedVersion = version.trim();
      if (trimmedName.isEmpty || trimmedVersion.isEmpty) continue;
      if (!_namePattern.hasMatch(trimmedName)) continue;
      if (!seen.add('$trimmedName@$trimmedVersion')) continue;
      result.add(
        NpmComponent(
          name: trimmedName,
          version: trimmedVersion,
          path: entry.name,
          licenses: LicenseDeclarations.fromNpm(
            decoded['license'],
            decoded['licenses'],
          ),
        ),
      );
    }
    return result;
  }
}
