import 'package:apk_parser/apk_parser.dart'
    show
        AndroidComponent,
        ApkReader,
        ContainerStructure,
        DexLibraryScanner,
        DexLibrarySignals,
        LibraryDetector,
        LibraryReport;
import 'package:flutter/material.dart';

import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/utils/component_catalog.dart';
import 'package:apk_info_tool/utils/libchecker_data.dart';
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
  Future<LibraryReport>? _future;

  @override
  void initState() {
    super.initState();
    _future = _scan();
  }

  Future<LibraryReport> _scan() async {
    final rules = await LibCheckerData.ensureLoaded();
    await LibCheckerData.ensureIconsLoaded();
    final reader = ApkReader();
    try {
      final opened = await reader.open(widget.apkPath);
      if (!opened.isOk) {
        throw StateError('open failed: ${opened.description}');
      }
      final entryNames = reader.listFiles();
      final dexPattern = RegExp(r'^classes\d*\.dex$');
      var signals = DexLibrarySignals.empty;
      var scannedBytes = 0;
      const maxTotalDexBytes = 96 * 1024 * 1024;
      for (final name in entryNames.where(dexPattern.hasMatch)) {
        final bytes = reader.readFile(name);
        if (bytes == null) continue;
        if (scannedBytes + bytes.length > maxTotalDexBytes) {
          signals = signals.merge(DexLibrarySignals.truncatedMarker);
          break;
        }
        scannedBytes += bytes.length;
        signals = signals.merge(DexLibraryScanner.scan(bytes));
      }
      return LibraryDetector.detect(
        rules: rules,
        packageName: widget.packageName ?? '',
        nativeLibraries: widget.structure.nativeLibraries,
        components: widget.components,
        dex: signals,
        archiveEntries: entryNames.toSet(),
      );
    } finally {
      reader.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = TranslationProvider.of(context).translations;
    return FutureBuilder<LibraryReport>(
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
        final components = ComponentCatalog.fromLibraryReport(
          snapshot.data,
          artifactPath: widget.apkPath,
        );
        return SbomPanel(
          components: components,
          onExportCycloneDx: widget.onExportCycloneDx,
          onExportSpdx: widget.onExportSpdx,
        );
      },
    );
  }
}
