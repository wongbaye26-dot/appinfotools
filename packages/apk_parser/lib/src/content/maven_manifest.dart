// Maven 清单读取（V3 F05 扩展）：`pom.properties` 给坐标，`pom.xml` 给许可证声明。
//
// 之前只读 `pom.properties`（groupId / artifactId / version）。Maven 构建的
// 库通常会把同目录的 `pom.xml` 一起打进 `META-INF/maven/<g>/<a>/`，里面有
// `<licenses><license><name>…</name>`。这是包里真实存在的结构化声明，
// 比从 DEX 字符串里猜许可证名可靠得多。
//
// 只读 `<licenses>` 下的 `<license><name>`；不解析继承的父 POM、不联网补全，
// 也不把名称映射成 SPDX 标识 —— 声明原文是什么就记什么。

import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../models.dart';
import 'license_declarations.dart';

/// `META-INF/maven/**/pom.properties` 的解析与 `pom.xml` 许可证声明提取。
class MavenPomLicenseParser {
  MavenPomLicenseParser._();

  /// 解析 `pom.xml` 文本里的 `<licenses>` 声明。
  ///
  /// 畸形 XML 返回空列表（不阻断解析，也不猜）。
  static List<String> parse(String xmlText) {
    var text = xmlText;
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    final XmlDocument document;
    try {
      document = XmlDocument.parse(text);
    } catch (_) {
      return const [];
    }
    final raw = <String>[];
    for (final element in document.descendants.whereType<XmlElement>()) {
      if (element.name.local != 'licenses') continue;
      for (final license in element.childElements) {
        if (license.name.local != 'license') continue;
        for (final child in license.childElements) {
          if (child.name.local != 'name') continue;
          raw.add(child.innerText);
          break;
        }
      }
    }
    return LicenseDeclarations.normalize(raw);
  }

  /// 解析 Java `.properties` 风格的 `pom.properties`（只取简单 `key=value`）。
  static Map<String, String> parseProperties(String text) {
    final props = <String, String>{};
    for (final line in text.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
      final eq = trimmed.indexOf('=');
      if (eq <= 0) continue;
      props[trimmed.substring(0, eq).trim()] = trimmed.substring(eq + 1).trim();
    }
    return props;
  }
}

/// 直接从归档读取 Maven 坐标（`pom.properties` + 同目录 `pom.xml` 的许可证）。
///
/// 与 `ApkReader._readMavenArtifacts` 的区别：这里不经过 APK 清单 / 资源表
/// 解析，也不使用 `BoundedReadLedger`（由调用方保证归档已通过打开检查）。
/// 用于 CLI 与报告补充数据这类「手上只有 Archive」的场景。
class MavenArtifactReader {
  MavenArtifactReader._();

  static const int maxArtifacts = 200;
  static const int maxPropertiesBytes = 64 * 1024;
  static const int maxPomXmlBytes = 256 * 1024;

  static List<MavenArtifact> read(Archive archive) {
    final result = <MavenArtifact>[];
    for (final file in archive.files) {
      if (result.length >= maxArtifacts) break;
      final name = file.name;
      if (!name.startsWith('META-INF/maven/') ||
          !name.endsWith('/pom.properties')) {
        continue;
      }
      if (!file.isFile) continue;
      if (file.size <= 0 || file.size > maxPropertiesBytes) continue;
      final text = utf8.decode(
        file.content as List<int>,
        allowMalformed: true,
      );
      final props = MavenPomLicenseParser.parseProperties(text);
      final segments = name.split('/');
      final groupId = props['groupId'] ??
          (segments.length >= 5 ? segments[segments.length - 3] : '');
      final artifactId = props['artifactId'] ??
          (segments.length >= 5 ? segments[segments.length - 2] : '');
      if (groupId.isEmpty || artifactId.isEmpty) continue;
      result.add(
        MavenArtifact(
          groupId: groupId,
          artifactId: artifactId,
          version: props['version'],
          path: name,
          licenses: _licensesFor(archive, name),
        ),
      );
    }
    result.sort((a, b) {
      final byGroup = a.groupId.compareTo(b.groupId);
      return byGroup != 0 ? byGroup : a.artifactId.compareTo(b.artifactId);
    });
    return result;
  }

  static List<String> _licensesFor(Archive archive, String propertiesPath) {
    final pomPath = propertiesPath.replaceFirst(
      RegExp(r'/pom\.properties$'),
      '/pom.xml',
    );
    if (pomPath == propertiesPath) return const [];
    final file = archive.findFile(pomPath);
    if (file == null || !file.isFile) return const [];
    if (file.size <= 0 || file.size > maxPomXmlBytes) return const [];
    final xmlText = utf8.decode(
      file.content as List<int>,
      allowMalformed: true,
    );
    return MavenPomLicenseParser.parse(xmlText);
  }
}
