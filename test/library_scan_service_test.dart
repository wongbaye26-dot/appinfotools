import 'package:apk_parser/apk_parser.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apk_info_tool/utils/libchecker_data.dart';
import 'package:apk_info_tool/utils/library_scan_service.dart';

/// 同一份文件在库识别与 SBOM 两个 Tab 里各要一份报告，但只应扫一次。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(LibraryScanService.clearCache);

  test('同一路径只扫一次，第二次命中缓存', () async {
    await LibCheckerData.ensureLoaded();
    const path = 'test/fixtures/apk/icon-png.apk';
    final reader = ApkReader();
    final opened = await reader.open(path);
    expect(opened.isOk, isTrue);
    final meta = await reader.parse();
    final components = meta!.components;
    reader.close();

    final first = await LibraryScanService.load(
      apkPath: path,
      packageName: meta.packageName,
      components: components,
      structure: const ContainerStructure(),
    );
    expect(LibraryScanService.scanCount, 1);

    final second = await LibraryScanService.load(
      apkPath: path,
      packageName: meta.packageName,
      components: components,
      structure: const ContainerStructure(),
    );
    expect(LibraryScanService.scanCount, 1);
    expect(identical(first, second), isTrue);
  });

  test('clearCache 后重新扫描', () async {
    await LibCheckerData.ensureLoaded();
    const path = 'test/fixtures/apk/icon-png.apk';
    final reader = ApkReader();
    await reader.open(path);
    final meta = await reader.parse();
    reader.close();

    await LibraryScanService.load(
      apkPath: path,
      packageName: meta!.packageName,
      components: meta.components,
      structure: const ContainerStructure(),
    );
    LibraryScanService.clearCache();
    await LibraryScanService.load(
      apkPath: path,
      packageName: meta.packageName,
      components: meta.components,
      structure: const ContainerStructure(),
    );
    expect(LibraryScanService.scanCount, 1);
  });
}
