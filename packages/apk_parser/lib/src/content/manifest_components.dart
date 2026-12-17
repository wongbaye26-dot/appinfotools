// 清单组件目录（V3 F05）：把包内结构化清单里的坐标与许可证声明
// 归一化成 `analysis_model` 的 Component。
//
// 与规则命中（LibChecker）组件分开：这里是「清单里明确写了什么」——
// 名称、版本来自 pom.properties / package.json / METADATA，许可证来自
// 同一份清单的声明字段。名称 + 版本都可证实时置信度才是 high。
//
// 声明不等于法律结论：`licenses` 只保留清单原文（清洗去重），不做 SPDX
// 映射、不推断适用性。

import 'package:analysis_model/analysis_model.dart';

import '../models.dart';
import 'npm_manifest.dart';
import 'pypi_metadata.dart';

class ManifestComponentCatalog {
  ManifestComponentCatalog._();

  /// 从 Maven / npm / PyPI 清单记录构造组件。
  ///
  /// [artifactPath] 是安装包自身路径（可选），会作为来源证据附在
  /// `sourceArtifacts` 里；清单文件路径（`pom.properties` / `package.json`
  /// / `METADATA`）已经各自带上。
  static List<Component> fromManifests({
    List<MavenArtifact> mavenArtifacts = const [],
    List<NpmComponent> npmPackages = const [],
    List<PypiComponent> pypiPackages = const [],
    String? artifactPath,
  }) {
    final seen = <String>{};
    final components = <Component>[];

    void add(Component component) {
      if (!seen.add(component.id)) return;
      components.add(component);
    }

    for (final artifact in mavenArtifacts) {
      final version = artifact.version?.trim();
      final hasVersion = version != null && version.isNotEmpty;
      add(
        Component.create(
          name: artifact.artifactId,
          namespace: artifact.groupId,
          ecosystem: ComponentEcosystem.maven,
          platform: ComponentPlatform.android,
          version: hasVersion ? version : null,
          licenses: artifact.licenses,
          identification: ComponentIdentificationMethod.mavenPom,
          confidence: hasVersion
              ? ComponentConfidence.high
              : ComponentConfidence.medium,
          sourceArtifacts: [
            artifact.path,
            if (artifactPath != null) artifactPath,
          ],
          relations: {
            ComponentRelationType.evidencedBy: ['maven:${artifact.coordinate}'],
          },
        ),
      );
    }

    for (final package in npmPackages) {
      final slash = package.name.indexOf('/');
      final scoped = package.name.startsWith('@') && slash > 0;
      add(
        Component.create(
          name: scoped ? package.name.substring(slash + 1) : package.name,
          namespace: scoped ? package.name.substring(0, slash) : null,
          ecosystem: ComponentEcosystem.npm,
          platform: ComponentPlatform.android,
          version: package.version,
          licenses: package.licenses,
          identification: ComponentIdentificationMethod.manifestName,
          confidence: ComponentConfidence.high,
          sourceArtifacts: [
            package.path,
            if (artifactPath != null) artifactPath
          ],
          relations: {
            ComponentRelationType.evidencedBy: [
              'npm:${package.name}@${package.version}',
            ],
          },
        ),
      );
    }

    for (final package in pypiPackages) {
      add(
        Component.create(
          name: package.name,
          ecosystem: ComponentEcosystem.pypi,
          platform: ComponentPlatform.android,
          version: package.version,
          licenses: package.licenses,
          identification: ComponentIdentificationMethod.manifestName,
          confidence: ComponentConfidence.high,
          sourceArtifacts: [
            package.path,
            if (artifactPath != null) artifactPath
          ],
          relations: {
            ComponentRelationType.evidencedBy: [
              'pypi:${package.name}@${package.version}',
            ],
          },
        ),
      );
    }

    return components;
  }
}
