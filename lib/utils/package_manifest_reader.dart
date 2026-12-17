// 包内清单组件的读取入口（V3 F05）。
//
// 报告补充数据、Android SBOM 面板都需要「打开归档 → 读 Maven / npm / PyPI
// 清单 → 归一化成 Component」。这里收口，避免两处各写一套打开/关闭逻辑。

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_parser/apk_parser.dart';

import 'package:apk_info_tool/utils/component_catalog.dart';

class PackageManifestReader {
  PackageManifestReader._();

  /// 打开 [apkPath] 读取包内清单组件。
  ///
  /// 返回 `null` 表示**打不开归档**（不是「没有清单组件」）—— 调用方据此
  /// 区分「没采集」与「采集到零个」。打不开时不会抛异常。
  static Future<List<Component>?> loadComponents(String apkPath) async {
    final reader = ApkReader();
    try {
      final opened = await reader.open(apkPath);
      if (!opened.isOk) return null;
      final archive = reader.archive;
      if (archive == null) return null;
      return ComponentCatalog.fromPackageManifests(
        mavenArtifacts: reader.readMavenArtifacts(),
        npmPackages: NpmPackageReader.read(archive),
        pypiPackages: PypiPackageReader.read(archive),
        artifactPath: apkPath,
      );
    } catch (_) {
      return null;
    } finally {
      reader.close();
    }
  }
}
