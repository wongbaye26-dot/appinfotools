// 许可证清单端到端：从 ZIP 夹具 → ApkReader / PackageManifestReader →
// 组件（带许可证声明）。夹具用 ZipEncoder 现造，不提交二进制样本。

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_parser/apk_parser.dart';
import 'package:apk_info_tool/utils/package_manifest_reader.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _buildArchive() {
  final archive = Archive();
  void add(String name, String text) {
    final bytes = utf8.encode(text);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  add(
    'META-INF/maven/com.example/sdk/pom.properties',
    'groupId=com.example\nartifactId=sdk\nversion=1.2.3\n',
  );
  add(
    'META-INF/maven/com.example/sdk/pom.xml',
    '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<project xmlns="http://maven.apache.org/POM/4.0.0">\n'
        '  <licenses><license><name>Apache-2.0</name></license></licenses>\n'
        '</project>\n',
  );
  add(
    'assets/package.json',
    '{"name":"left-pad","version":"1.3.0","license":"MIT"}',
  );
  add(
    'site-packages/demo-1.0.0.dist-info/METADATA',
    'Name: demo\nVersion: 1.0.0\n'
        'Classifier: License :: OSI Approved :: BSD License\n\n',
  );
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  test('ApkReader.readMavenArtifacts 带上同目录 pom.xml 的许可证', () async {
    final dir = Directory.systemTemp.createTempSync('license-inventory');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/demo.apk')
      ..writeAsBytesSync(_buildArchive());

    final reader = ApkReader();
    final open = await reader.open(file.path);
    expect(open.isOk, isTrue);
    try {
      final artifacts = reader.readMavenArtifacts();
      expect(artifacts.single.coordinate, 'com.example:sdk');
      expect(artifacts.single.licenses, ['Apache-2.0']);
    } finally {
      reader.close();
    }
  });

  test('PackageManifestReader 读取三类清单组件与许可证声明', () async {
    final dir = Directory.systemTemp.createTempSync('license-inventory');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/demo.apk')
      ..writeAsBytesSync(_buildArchive());

    final components = await PackageManifestReader.loadComponents(file.path);
    expect(components, isNotNull);
    final byName = {for (final c in components!) c.name: c};
    expect(byName['sdk']!.ecosystem, ComponentEcosystem.maven);
    expect(byName['sdk']!.licenses, ['Apache-2.0']);
    expect(byName['left-pad']!.ecosystem, ComponentEcosystem.npm);
    expect(byName['left-pad']!.licenses, ['MIT']);
    expect(byName['demo']!.ecosystem, ComponentEcosystem.pypi);
    expect(byName['demo']!.licenses, ['BSD License']);
    expect(byName['sdk']!.sourceArtifacts, contains(file.path));
  });

  test('PackageManifestReader 打不开文件时返回 null（不是空列表）', () async {
    final components =
        await PackageManifestReader.loadComponents('/tmp/missing-license.apk');
    expect(components, isNull);
  });
}
