import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:apk_info_tool/utils/logger.dart';

/// 一台通过 usbmuxd 连接的 iOS 设备。
class IosDevice {
  final String udid;
  final String name;
  final String version;

  /// 机型标识，如 `iPhone15,2`；取不到时为 `null`。
  final String? model;

  const IosDevice({
    required this.udid,
    required this.name,
    required this.version,
    this.model,
  });

  @override
  String toString() => '$name (${model ?? 'iOS'}) $version · $udid';
}

/// iOS 安装所需的外部命令，都来自 libimobiledevice。
///
/// macOS 上 `brew install libimobiledevice ideviceinstaller` 即可；
/// 本应用不代下载，只检测与调用。
class IosToolchain {
  final String? ideviceId;
  final String? ideviceInfo;
  final String? ideviceinstaller;

  const IosToolchain({this.ideviceId, this.ideviceInfo, this.ideviceinstaller});

  bool get available => ideviceId != null && ideviceinstaller != null;

  /// 在 `PATH` 里查找命令。
  ///
  /// 手动扫目录而不是起 `which` 子进程：探测要在首帧前跑完，起进程慢一个
  /// 量级；也便于测试注入。
  factory IosToolchain.detect(
      {String? pathEnv, bool Function(String)? exists}) {
    final env = pathEnv ?? Platform.environment['PATH'] ?? '';
    final check = exists ?? (String path) => File(path).existsSync();
    String? look(String name) {
      for (final dir in env.split(Platform.isWindows ? ';' : ':')) {
        if (dir.isEmpty) continue;
        final candidate = '$dir${Platform.pathSeparator}$name';
        if (check(candidate)) return candidate;
      }
      return null;
    }

    return IosToolchain(
      ideviceId: look('idevice_id'),
      ideviceInfo: look('ideviceinfo'),
      ideviceinstaller: look('ideviceinstaller'),
    );
  }
}

/// `idevice_id -l` 的输出 → UDID 列表。
///
/// 输出是「一行一个 UDID」，但有的版本会先打印警告，所以只接受形如 UDID
/// 的 token，避免把警告文案当成设备。
List<String> parseIosUdidList(String output) {
  final result = <String>[];
  for (final raw in const LineSplitter().convert(output)) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (!RegExp(r'^[0-9a-fA-F][0-9a-fA-F-]{15,63}$').hasMatch(line)) continue;
    result.add(line);
  }
  return result;
}

/// `ideviceinfo` 的 `Key: Value` 输出 → [IosDevice]。
///
/// 取不到 DeviceName / ProductVersion 时给出明确占位，而不是拼出一个
/// 空壳名字。
IosDevice parseIosDeviceInfo(String udid, String output) {
  final values = <String, String>{};
  for (final raw in const LineSplitter().convert(output)) {
    final index = raw.indexOf(':');
    if (index <= 0) continue;
    values[raw.substring(0, index).trim()] = raw.substring(index + 1).trim();
  }
  final name = values['DeviceName'];
  final version = values['ProductVersion'];
  return IosDevice(
    udid: udid,
    name: (name == null || name.isEmpty) ? udid : name,
    version: (version == null || version.isEmpty) ? '-' : version,
    model: values['ProductType'],
  );
}

/// 设备上已安装的一个应用（`ideviceinstaller -l` 的一行）。
class IosInstalledApp {
  final String bundleId;

  /// 版本取不到时为 `null` —— 不写空串冒充「已知为空」。
  final String? version;

  const IosInstalledApp({required this.bundleId, this.version});

  @override
  String toString() => version == null ? bundleId : '$bundleId $version';
}

/// `ideviceinstaller -l` 的输出 → 已安装应用。
///
/// 不同版本的输出分隔符不一样（逗号或 ` - `），表头也不同（`Total: N apps`、
/// `CFBundleIdentifier, CFBundleVersion`）。这里只认「首个 token 像 bundle id」
/// 的行，其余一律跳过 —— 把表头当应用比漏掉一条更糟。
List<IosInstalledApp> parseInstalledApps(String output) {
  final bundleAtStart = RegExp(r'^([A-Za-z0-9_]+(?:\.[A-Za-z0-9_]+)+)');
  final versionLike = RegExp(r'\d+(?:\.\d+)*');
  final result = <IosInstalledApp>[];
  for (final raw in const LineSplitter().convert(output)) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    final match = bundleAtStart.firstMatch(line);
    if (match == null) continue;
    final bundle = match.group(1)!;
    final rest = line.substring(match.end).trim();
    // 版本只在「像版本」时采用（数字开头的 token），否则宁可 null。
    final version = versionLike.firstMatch(rest)?.group(0);
    if (result.any((a) => a.bundleId == bundle)) continue;
    result.add(IosInstalledApp(bundleId: bundle, version: version));
  }
  result.sort((a, b) => a.bundleId.compareTo(b.bundleId));
  return result;
}

/// [IosInstallService.listApps] 的结果：应用列表 + 失败原因（成功时为 null）。
class IosAppsResult {
  final List<IosInstalledApp> apps;
  final String? error;

  const IosAppsResult({required this.apps, this.error});
}

/// 通过 libimobiledevice 安装 .ipa。
///
/// 与 adb 一样是「把包送到设备」，不启动应用。失败原因保留工具原始输出，
/// 便于区分签名问题、设备未信任、工具缺失。
class IosInstallService {
  final IosToolchain toolchain;
  final Duration timeout;

  const IosInstallService({
    required this.toolchain,
    this.timeout = const Duration(minutes: 5),
  });

  /// 枚举设备。工具缺失时返回空列表（调用方看 [toolchain] 判断原因）。
  Future<List<IosDevice>> listDevices() async {
    final idTool = toolchain.ideviceId;
    if (idTool == null) return const [];
    try {
      final result = await Process.run(idTool, const ['-l'])
          .timeout(const Duration(seconds: 10));
      final udids = parseIosUdidList('${result.stdout}');
      final devices = <IosDevice>[];
      final infoTool = toolchain.ideviceInfo;
      for (final udid in udids) {
        if (infoTool == null) {
          devices.add(IosDevice(udid: udid, name: udid, version: '-'));
          continue;
        }
        try {
          final info = await Process.run(infoTool, ['-u', udid])
              .timeout(const Duration(seconds: 10));
          devices.add(parseIosDeviceInfo(udid, '${info.stdout}'));
        } catch (e) {
          log.warning('ideviceinfo failed for $udid: $e');
          devices.add(IosDevice(udid: udid, name: udid, version: '-'));
        }
      }
      return devices;
    } catch (e) {
      log.warning('idevice_id failed: $e');
      return const [];
    }
  }

  /// 安装，逐行回调输出。返回 `true` 表示 `ideviceinstaller` 退出码为 0。
  Future<bool> install(
    String ipaPath, {
    String? udid,
    void Function(String line)? onLine,
  }) =>
      _run(
        [
          '-i',
          ipaPath,
          if (udid != null) ...['-u', udid]
        ],
        onLine: onLine,
      );

  /// 列出设备上已安装的应用。
  ///
  /// 失败与「设备上确实没装应用」必须区分：前者带 `error`，后者是空列表 +
  /// `error == null`。混在一起会让人以为设备是干净的。
  Future<IosAppsResult> listApps(String udid) async {
    final tool = toolchain.ideviceinstaller;
    if (tool == null) {
      return const IosAppsResult(apps: [], error: 'ideviceinstaller not found');
    }
    try {
      final result = await Process.run(tool, ['-l', '-u', udid])
          .timeout(const Duration(seconds: 20));
      if (result.exitCode != 0) {
        return IosAppsResult(
          apps: const [],
          error: 'exit code ${result.exitCode}',
        );
      }
      return IosAppsResult(apps: parseInstalledApps('${result.stdout}'));
    } catch (e) {
      return IosAppsResult(apps: const [], error: '$e');
    }
  }

  /// 卸载，按 bundle id。
  ///
  /// 用 `-U`（uninstall）。这里不传 IPA 路径 —— 卸载针对**设备上已装的**应用，
  /// 与手头这个包是否同版本无关；调用方负责确认 bundle id 来自用户看到的包。
  Future<bool> uninstall(
    String bundleId, {
    String? udid,
    void Function(String line)? onLine,
  }) =>
      _run(
        [
          '-U',
          bundleId,
          if (udid != null) ...['-u', udid]
        ],
        onLine: onLine,
      );

  Future<bool> _run(
    List<String> args, {
    void Function(String line)? onLine,
  }) async {
    final tool = toolchain.ideviceinstaller;
    if (tool == null) return false;
    onLine?.call('$tool ${args.join(' ')}');
    final process = await Process.start(tool, args);
    final outSub = process.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((line) => onLine?.call(line));
    final errSub = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((line) => onLine?.call(line));
    final exitCode = await process.exitCode.timeout(
      timeout,
      onTimeout: () {
        process.kill();
        return -1;
      },
    );
    await outSub.cancel();
    await errSub.cancel();
    onLine?.call('exit code: $exitCode');
    return exitCode == 0;
  }
}
