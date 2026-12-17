import 'dart:convert';

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_parser/apk_parser.dart';
import 'package:archive/archive.dart';
import 'package:test/test.dart';

Archive _zip(Map<String, String> files) {
  final archive = Archive();
  for (final entry in files.entries) {
    final bytes = utf8.encode(entry.value);
    archive.addFile(ArchiveFile(entry.key, bytes.length, bytes));
  }
  return archive;
}

const String _pom = '''
<?xml version="1.0" encoding="UTF-8"?>
<project xmlns="http://maven.apache.org/POM/4.0.0">
  <modelVersion>4.0.0</modelVersion>
  <groupId>com.example</groupId>
  <artifactId>sdk</artifactId>
  <version>1.2.3</version>
  <licenses>
    <license>
      <name>Apache License, Version 2.0</name>
      <url>https://www.apache.org/licenses/LICENSE-2.0.txt</url>
    </license>
    <license>
      <name>  MIT  </name>
    </license>
  </licenses>
</project>
''';

void main() {
  test('解析 pom.xml 的 <licenses> 声明（含命名空间与空白清洗）', () {
    expect(
      MavenPomLicenseParser.parse(_pom),
      ['Apache License, Version 2.0', 'MIT'],
    );
  });

  test('畸形 XML、没有 <licenses> 时返回空列表', () {
    expect(MavenPomLicenseParser.parse('<project><licenses>'), isEmpty);
    expect(
      MavenPomLicenseParser.parse('<project><name>x</name></project>'),
      isEmpty,
    );
  });

  test('MavenArtifactReader 同时读坐标与同目录 pom.xml 的许可证', () {
    final artifacts = MavenArtifactReader.read(
      _zip({
        'META-INF/maven/com.example/sdk/pom.properties':
            'groupId=com.example\nartifactId=sdk\nversion=1.2.3\n',
        'META-INF/maven/com.example/sdk/pom.xml': _pom,
        'META-INF/maven/com.other/lib/pom.properties':
            'groupId=com.other\nartifactId=lib\nversion=0.9\n',
      }),
    );
    final byArtifact = {for (final a in artifacts) a.artifactId: a};
    expect(byArtifact['sdk']!.version, '1.2.3');
    expect(
      byArtifact['sdk']!.licenses,
      ['Apache License, Version 2.0', 'MIT'],
    );
    // 没打包 pom.xml：坐标照常保留，许可证为空（不是「无许可证」）。
    expect(byArtifact['lib']!.licenses, isEmpty);
  });

  test('路径兜底：pom.properties 缺 groupId/artifactId 时从路径取', () {
    final artifacts = MavenArtifactReader.read(
      _zip({
        'META-INF/maven/com.example/sdk/pom.properties': 'version=1.0\n',
      }),
    );
    expect(artifacts.single.coordinate, 'com.example:sdk');
    expect(artifacts.single.version, '1.0');
  });

  test('ManifestComponentCatalog：清单组件带许可证、置信度与 purl', () {
    final components = ManifestComponentCatalog.fromManifests(
      mavenArtifacts: MavenArtifactReader.read(
        _zip({
          'META-INF/maven/com.example/sdk/pom.properties':
              'groupId=com.example\nartifactId=sdk\nversion=1.2.3\n',
          'META-INF/maven/com.example/sdk/pom.xml': _pom,
        }),
      ),
      npmPackages: NpmPackageReader.read(
        _zip({
          'assets/package.json':
              '{"name":"@scope/pkg","version":"2.0.0","license":"ISC"}',
        }),
      ),
      pypiPackages: PypiPackageReader.read(
        _zip({
          'site-packages/flask-3.0.0.dist-info/METADATA':
              'Name: flask\nVersion: 3.0.0\n'
                  'Classifier: License :: OSI Approved :: BSD License\n\n',
        }),
      ),
      artifactPath: 'demo.apk',
    );
    final byName = {for (final c in components) c.name: c};
    final maven = byName['sdk']!;
    expect(maven.ecosystem, ComponentEcosystem.maven);
    expect(maven.purl, startsWith('pkg:maven/com.example/sdk@1.2.3'));
    expect(maven.licenses, ['Apache License, Version 2.0', 'MIT']);
    expect(maven.confidence, ComponentConfidence.high);
    expect(maven.sourceArtifacts,
        contains('META-INF/maven/com.example/sdk/pom.properties'));
    expect(maven.sourceArtifacts, contains('demo.apk'));

    final npm = byName['pkg']!;
    expect(npm.ecosystem, ComponentEcosystem.npm);
    expect(npm.purl, startsWith('pkg:npm/%40scope/pkg@2.0.0'));
    expect(npm.licenses, ['ISC']);

    final pypi = byName['flask']!;
    expect(pypi.ecosystem, ComponentEcosystem.pypi);
    expect(pypi.purl, startsWith('pkg:pypi/flask@3.0.0'));
    expect(pypi.licenses, ['BSD License']);
  });
}
