// iOS 组件身份（V3 3.2）：把嵌套 framework / appex 映射成 Component。
//
// 身份来自每个 bundle 自己的 Info.plist（解析阶段已读取，见
// `IosNestedBinary.bundleIdentifier` / `shortVersion`）。取不到就**留空**：
// 用目录名猜版本会让 SBOM 出现无法追溯的「1.0」。

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/ipaparser/ipa_analysis.dart';
import 'package:path/path.dart' as path;

class IosComponentCatalog {
  /// 从嵌套二进制列表构造组件。
  ///
  /// 名称优先 `CFBundleIdentifier`（唯一、可 grep），其次 bundle 目录名；
  /// 版本只在 Info.plist 里读到 `CFBundleShortVersionString` 时才写。
  static List<Component> fromNestedBinaries(
    List<IosNestedBinary>? binaries, {
    String? artifactPath,
  }) {
    if (binaries == null || binaries.isEmpty) return const [];
    final seen = <String>{};
    final components = <Component>[];
    for (final binary in binaries) {
      final identifier = binary.bundleIdentifier;
      final name = identifier ?? path.basename(binary.bundlePath);
      if (!seen.add(name)) continue;
      final hasVersion = binary.shortVersion != null;
      components.add(
        Component.create(
          name: name,
          version: binary.shortVersion,
          ecosystem: ComponentEcosystem.generic,
          platform: ComponentPlatform.ios,
          identification: ComponentIdentificationMethod.frameworkBundle,
          confidence: identifier != null && hasVersion
              ? ComponentConfidence.high
              : ComponentConfidence.medium,
          sourceArtifacts: artifactPath == null ? const [] : [artifactPath],
          relations: {
            ComponentRelationType.evidencedBy: ['bundle:${binary.bundlePath}'],
          },
        ),
      );
    }
    return components;
  }
}
