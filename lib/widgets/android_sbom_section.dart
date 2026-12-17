import 'package:analysis_model/analysis_model.dart' show Component;
import 'package:apk_parser/apk_parser.dart'
    show AndroidComponent, ContainerStructure, LibraryReport;
import 'package:material_ui/material_ui.dart';

import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/utils/component_catalog.dart';
import 'package:apk_info_tool/utils/library_scan_service.dart';
import 'package:apk_info_tool/utils/package_manifest_reader.dart';
import 'package:apk_info_tool/widgets/sbom_panel.dart';

/// Android 的 SBOM 组件视图。
///
/// 组件来自库识别结果（规则命中），不是从 Maven 坐标读出来的；`ComponentCatalog`
/// 已把置信度统一标成 low，这里不重复解释。扫描逻辑与库识别面板一致：
/// 同样的 96 MiB 上限、同样的截断标记 —— 超限只影响完整性，不影响已识别部分。
class AndroidSbomSection extends StatefulWidget {
  const AndroidSbomSection({
    super.key,
    required this.apkPath,
    required this.packageName,
    required this.components,
    required this.structure,
    this.onExportCycloneDx,
    this.onExportSpdx,
  });

  final String apkPath;
  final String? packageName;
  final List<AndroidComponent> components;
  final ContainerStructure structure;

  /// 导出入口由页面注入（面板没有分析结果与安装包路径）。
  final VoidCallback? onExportCycloneDx;
  final VoidCallback? onExportSpdx;

  @override
  State<AndroidSbomSection> createState() => _AndroidSbomSectionState();
}

class _AndroidSbomSectionState extends State<AndroidSbomSection> {
  Future<({LibraryReport report, List<Component> manifests})>? _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<({LibraryReport report, List<Component> manifests})> _load() async {
    final report = await LibraryScanService.load(
      apkPath: widget.apkPath,
      packageName: widget.packageName,
      components: widget.components,
      structure: widget.structure,
    );
    final manifests =
        await PackageManifestReader.loadComponents(widget.apkPath) ??
            const <Component>[];
    return (report: report, manifests: manifests);
  }

  @override
  Widget build(BuildContext context) {
    final t = TranslationProvider.of(context).translations;
    return FutureBuilder<({LibraryReport report, List<Component> manifests})>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Card(
            child: ListTile(
              leading: const Icon(Icons.error_outline),
              title: Text(t.sbom_ui.hint),
              subtitle: Text('${snapshot.error}'),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Card(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
          );
        }
        final data = snapshot.data!;
        final components = [
          ...ComponentCatalog.fromLibraryReport(
            data.report,
            artifactPath: widget.apkPath,
          ),
          ...data.manifests,
        ];
        return SbomPanel(
          components: components,
          onExportCycloneDx: widget.onExportCycloneDx,
          onExportSpdx: widget.onExportSpdx,
        );
      },
    );
  }
}
