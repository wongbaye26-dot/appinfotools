import 'dart:convert';
import 'dart:io';

import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/utils/adb_install_error.dart';
import 'package:apk_info_tool/utils/apks_toc.dart';
import 'package:apk_info_tool/utils/command_tools.dart';
import 'package:apk_info_tool/utils/logger.dart';
import 'package:apk_info_tool/utils/zip_guard.dart';
import 'package:apk_info_tool/utils/zip_helper.dart';
// 只为 `visibleForTesting`：解包路径必须逐个条目过 ZipGuard，这条约束要有回归
// 测试；`@visibleForTesting` 由分析器强制（门禁带 `--fatal-warnings`），
// 因此它不会成为生产代码可用的公共 API。
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as path;

class XapkInstaller {
  bool _isCancelled = false;
  Process? _currentProcess;

  /// 最近一次 adb 调用的原始输出（截断到 64 KiB）。
  String lastOutput = '';

  /// 最近一次失败里能识别出的稳定失败码；没有时为 `null`。
  String? get lastFailureCode => adbInstallFailureCode(lastOutput);

  /// 取消当前安装
  void cancel() {
    _isCancelled = true;
    _currentProcess?.kill();
  }

  Future<Map<String, dynamic>?> _loadManifestData(ZipHelper zip) async {
    final manifestData = await zip.readFileContent('manifest.json') ??
        await zip.readFileContent('info.json') ??
        await zip.readFileContent('meta.json');
    if (manifestData == null) return null;
    final manifestJson = utf8.decode(manifestData, allowMalformed: true);
    return Map<String, dynamic>.from(jsonDecode(manifestJson));
  }

  List<String> _splitApksFromManifest(Map<String, dynamic> manifest) {
    final rawSplits =
        manifest['split_apks'] ?? manifest['apks'] ?? manifest['splits'];
    if (rawSplits is List) {
      final result = <String>[];
      // **按出现顺序去重。** manifest 由打包器生成，重复列同一个分包并不罕见
      // （合并脚本时尤甚）；不去重的话，同一个条目会被解两次、路径被传给
      // `adb install-multiple` 两次，adb 直接报错退出。
      final seen = <String>{};
      for (final e in rawSplits) {
        final value = e is String
            ? e
            : (e is Map
                    ? (Map<String, dynamic>.from(e))['file'] ??
                        (Map<String, dynamic>.from(e))['path'] ??
                        (Map<String, dynamic>.from(e))['apk'] ??
                        (Map<String, dynamic>.from(e))['name']
                    : null)
                ?.toString();
        if (value == null || value.isEmpty) continue;
        if (!seen.add(value)) continue;
        result.add(value);
      }
      return result;
    }
    return [];
  }

  String? _packageNameFromManifest(Map<String, dynamic> manifest) {
    return (manifest['package_name'] ?? manifest['packageName'])?.toString();
  }

  Map<String, String> _expansionPathsFromManifest(
      Map<String, dynamic> manifest) {
    final expansions = manifest['expansions'] ?? manifest['obb_files'];
    if (expansions is! List) return {};
    final map = <String, String>{};
    for (final entry in expansions) {
      if (entry is! Map) continue;
      final item = Map<String, dynamic>.from(entry);
      final installPath =
          (item['install_path'] ?? item['path'] ?? item['installPath'])
              ?.toString();
      if (installPath == null || installPath.isEmpty) continue;
      map[path.basename(installPath)] = installPath.replaceAll('\\', '/');
    }
    return map;
  }

  bool _isBaseApk(String apkPath) {
    final name = path.basenameWithoutExtension(apkPath).toLowerCase();
    return name == 'base' ||
        name.startsWith('base-') ||
        name.startsWith('base_') ||
        name.startsWith('base.');
  }

  Future<String?> _extractPackageNameFromApk(String apkPath) async {
    try {
      final aaptPath = CommandTools.findAapt2Path();
      if (aaptPath == null || aaptPath.isEmpty) {
        log.warning('aapt2 not found');
        return null;
      }
      final result = await Process.run(
        aaptPath,
        ['dump', 'badging', apkPath],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      if (result.exitCode != 0) return null;
      final match =
          RegExp(r"package: name='([^']+)'").firstMatch(result.stdout);
      return match?.group(1);
    } catch (e) {
      log.warning('Failed to parse package name from APK: $e');
      return null;
    }
  }

  /// 读 APKS 的 `toc.pb`，只保留归档里实际存在的条目。
  Future<List<String>> _tocApks(ZipHelper zip) async {
    final bytes = await zip.readFileContent('toc.pb');
    if (bytes == null || bytes.isEmpty) return const [];
    final declared = parseApksToc(bytes);
    if (declared.isEmpty) return const [];
    final present = zip.listFiles(extension: '.apk').toSet();
    return declared.where(present.contains).toList();
  }

  /// 获取XAPK中的所有分包
  Future<List<String>?> getSplitApks(String xapkPath) async {
    final zip = ZipHelper();
    try {
      if (!(await zip.open(xapkPath)).isOk) return null;
      var splitApks = await _tocApks(zip);
      final manifest = splitApks.isEmpty ? await _loadManifestData(zip) : null;
      if (splitApks.isEmpty) {
        splitApks =
            manifest == null ? <String>[] : _splitApksFromManifest(manifest);
      }
      if (splitApks.isEmpty) {
        splitApks = zip.listFiles(extension: '.apk');
      }

      if (splitApks.isEmpty) return null;
      splitApks.sort((a, b) {
        final aName = path.basenameWithoutExtension(a).toLowerCase();
        final bName = path.basenameWithoutExtension(b).toLowerCase();
        final aBase = aName == 'base' ||
            aName.startsWith('base-') ||
            aName.startsWith('base_') ||
            aName.startsWith('base.');
        final bBase = bName == 'base' ||
            bName.startsWith('base-') ||
            bName.startsWith('base_') ||
            bName.startsWith('base.');
        if (aBase != bBase) return aBase ? -1 : 1;
        return a.compareTo(b);
      });
      return splitApks;
    } catch (e) {
      log.severe('Failed to get split APKs: $e');
      return null;
    } finally {
      zip.close();
    }
  }

  /// 执行进程并支持取消
  Future<int> _runProcess(String executable, List<String> args) async {
    if (_isCancelled) return -1;

    final process = await Process.start(executable, args);
    _currentProcess = process;
    lastOutput = '';

    // 边读边保留尾部输出：既防止管道缓冲区满导致进程死锁，也让安装页
    // 能把 `INSTALL_FAILED_*` 映射成本地化文案，而不是只报退出码。
    const maxKeep = 64 * 1024;
    final buffer = StringBuffer();
    void add(String chunk) {
      buffer.write(chunk);
      if (buffer.length > maxKeep) {
        final text = buffer.toString();
        buffer
          ..clear()
          ..write(text.substring(text.length - maxKeep));
      }
    }

    final stdoutDone = process.stdout
        .transform(const SystemEncoding().decoder)
        .listen(add)
        .asFuture<void>();
    final stderrDone = process.stderr
        .transform(const SystemEncoding().decoder)
        .listen(add)
        .asFuture<void>();
    final exitCode = await process.exitCode;
    await Future.wait([stdoutDone, stderrDone]);
    lastOutput = buffer.toString().trim();
    _currentProcess = null;

    return exitCode;
  }

  /// 安装XAPK文件
  /// [xapkPath] XAPK文件路径
  /// [deviceId] 设备ID
  /// [installOptions] 安装选项
  /// [selectedSplits] 选中的分包，如果为null则安装所有分包
  /// [isCancelled] 检查是否已取消的回调
  /// 把归档条目名安全地拼到解包根目录下 —— **每一个解包点都必须先过这里**。
  ///
  /// 归档来自互联网，条目名可以是 `../../.ssh/authorized_keys`。守卫本身在
  /// `ZipGuard.safeJoin`（拒绝 `..` / 绝对路径 / 盘符 / UNC / `~`）；这里是
  /// XAPK 安装路径上的唯一入口，`test/xapk_installer_test.dart` 既测它的行为，
  /// 也**逐点断言每个 `zip.extractFile(...)` 之前都调过它**。
  ///
  /// `@visibleForTesting`：Dart 的私有性是库级的，测试看不到 `_foo`，
  /// 因此用公开名 + 注解（分析器只允许测试调用）。
  @visibleForTesting
  String safeExtractJoin(String root, String entry) =>
      ZipGuard.safeJoin(root, entry);

  Future<bool> install(
    String xapkPath,
    String deviceId,
    List<String> installOptions, {
    Map<String, bool>? selectedSplits,
    bool Function()? isCancelled,

    /// 安装过程的阶段日志（面向用户，直接进安装页的日志区）。
    ///
    /// 只报**阶段**，不报 adb 的原始输出 —— `install-multiple` 的输出在
    /// `_runProcess` 里没有逐行暴露，为了日志去改进程管道不值得。分包安装
    /// 的用户最需要知道的是「卡在解压还是卡在安装」。
    void Function(String message)? onLog,

    /// 测试用：覆盖临时目录，便于断言「失败后没有残留」。
    @visibleForTesting Directory? tempDirOverride,

    /// 测试用：覆盖解包预算，用小预算验证「超限即中止」。
    @visibleForTesting int? maxSessionBytes,

    /// 测试用：覆盖 adb 可执行文件路径。
    ///
    /// 测试不能假设「本机没装 adb」：装了 adb 的机器上，无设备时
    /// `adb install-multiple` 会先拉起 adb server 并可能长时间不返回，
    /// 让「解包成功」这条用例挂到超时。传一个不存在的路径可以稳定地
    /// 得到「解包已完成、随后因 adb 不可用失败」这条路径。
    @visibleForTesting String? adbPathOverride,
  }) async {
    _isCancelled = false;
    final tempDir = tempDirOverride ??
        await Directory.systemTemp.createTemp('xapk_installer');
    final zip = ZipHelper(maxSessionBytes: maxSessionBytes);
    try {
      // 检查是否已取消
      if (isCancelled?.call() ?? false) {
        _isCancelled = true;
        return false;
      }

      // 解压XAPK
      onLog?.call(t.install.log_open_container);
      if (!(await zip.open(xapkPath)).isOk) {
        log.severe('Failed to open XAPK file');
        onLog?.call(t.install.log_open_failed);
        return false;
      }

      final tocApks = await _tocApks(zip);
      final manifest = tocApks.isEmpty ? await _loadManifestData(zip) : null;
      final manifestSplitApks =
          manifest == null ? <String>[] : _splitApksFromManifest(manifest);

      // 获取所有APK文件：toc.pb（APKS）> manifest > 目录枚举。
      final splitApks = tocApks.isNotEmpty
          ? tocApks
          : (manifestSplitApks.isNotEmpty
              ? manifestSplitApks
              : zip.listFiles(extension: '.apk'));
      if (splitApks.isEmpty) {
        log.severe('Failed to get split APKs from manifest');
        return false;
      }

      // 如果没有指定选中的分包，则安装所有分包
      var apksToInstall = selectedSplits == null
          ? splitApks
          : splitApks.where((apk) => selectedSplits[apk] ?? false).toList();

      if (apksToInstall.isEmpty) {
        log.severe('No APKs selected for installation');
        return false;
      }

      // 检查是否已取消
      if (_isCancelled || (isCancelled?.call() ?? false)) {
        return false;
      }

      onLog?.call(t.install.log_split_summary(
          total: '${splitApks.length}', count: '${apksToInstall.length}'));

      // 解压需要安装的APK
      String? baseApkPath;
      for (final apk in apksToInstall) {
        if (_isCancelled || (isCancelled?.call() ?? false)) {
          return false;
        }

        final apkPath = safeExtractJoin(tempDir.path, apk);
        final apkDir = Directory(path.dirname(apkPath));
        if (!await apkDir.exists()) {
          await apkDir.create(recursive: true);
        }
        if (!await zip.extractFile(apk, apkPath)) {
          log.severe('Failed to extract APK: $apk');
          return false;
        }
        if (baseApkPath == null && _isBaseApk(apk)) {
          baseApkPath = apkPath;
        }
      }

      // 检查是否已取消
      if (_isCancelled || (isCancelled?.call() ?? false)) {
        return false;
      }

      onLog?.call(t.install.log_extracted);

      // 构建安装命令
      final adbPath = adbPathOverride ?? CommandTools.getAdbPath();
      final apkPaths =
          apksToInstall.map((apk) => safeExtractJoin(tempDir.path, apk));
      final args = [
        '-s',
        deviceId,
        'install-multiple',
        ...installOptions,
        ...apkPaths,
      ];

      // 执行安装命令
      final exitCode = await _runProcess(adbPath, args);
      if (_isCancelled || (isCancelled?.call() ?? false)) {
        return false;
      }
      if (exitCode != 0) {
        log.severe('Failed to install APKs, exit code: $exitCode');
        onLog?.call(t.install.log_install_failed(code: '$exitCode'));
        return false;
      }
      onLog?.call(t.install.log_install_done);

      // 安装OBB文件
      final obbEntries = zip.listFiles(extension: '.obb');
      if (obbEntries.isNotEmpty) {
        String? packageName =
            manifest == null ? null : _packageNameFromManifest(manifest);
        packageName ??= baseApkPath == null
            ? null
            : await _extractPackageNameFromApk(baseApkPath);
        final expansionPaths = manifest == null
            ? <String, String>{}
            : _expansionPathsFromManifest(
                manifest,
              );

        for (final obb in obbEntries) {
          // 检查是否已取消
          if (_isCancelled || (isCancelled?.call() ?? false)) {
            return false;
          }

          final obbLocalPath = safeExtractJoin(tempDir.path, obb);
          final obbDir = Directory(path.dirname(obbLocalPath));
          if (!await obbDir.exists()) {
            await obbDir.create(recursive: true);
          }
          if (!await zip.extractFile(obb, obbLocalPath)) {
            log.severe('Failed to extract OBB: $obb');
            return false;
          }

          final normalized = obb.replaceAll('\\', '/');
          final obbName = path.basename(obb);
          String? devicePath = expansionPaths[obbName];
          if (devicePath == null) {
            final marker = 'Android/obb/';
            final markerIndex = normalized.indexOf(marker);
            if (markerIndex != -1) {
              devicePath = '/sdcard/${normalized.substring(markerIndex)}';
            } else if (packageName != null && packageName.isNotEmpty) {
              devicePath = '/sdcard/Android/obb/$packageName/$obbName';
            }
          }

          if (devicePath == null || devicePath.isEmpty) {
            log.warning('Skip OBB without install path: $obb');
            continue;
          }

          final deviceDir = path.posix.dirname(devicePath);
          final mkdirExitCode = await _runProcess(
            adbPath,
            ['-s', deviceId, 'shell', 'mkdir', '-p', deviceDir],
          );
          if (_isCancelled || (isCancelled?.call() ?? false)) {
            return false;
          }
          if (mkdirExitCode != 0) {
            log.severe('Failed to create OBB dir');
            return false;
          }

          final pushExitCode = await _runProcess(
            adbPath,
            ['-s', deviceId, 'push', obbLocalPath, devicePath],
          );
          if (_isCancelled || (isCancelled?.call() ?? false)) {
            return false;
          }
          if (pushExitCode != 0) {
            log.severe('Failed to push OBB');
            return false;
          }
        }
      }

      return true;
    } catch (e) {
      log.severe('Failed to install XAPK: $e');
      return false;
    } finally {
      _currentProcess = null;
      zip.close();
      // 清理临时文件
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  }
}
