import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:analysis_model/analysis_model.dart';
import 'package:archive_safety/archive_safety.dart' show readLocalEntryPrefix;
import 'package:apk_info_tool/apkparser/adaptive_icon_renderer.dart';
import 'package:apk_info_tool/config.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/utils/cancellable_task.dart';
import 'package:apk_info_tool/utils/command_tools.dart';
import 'package:apk_info_tool/utils/content_digest.dart';
import 'package:apk_info_tool/utils/image_guard.dart';
import 'package:apk_info_tool/utils/logger.dart';
import 'package:apk_info_tool/utils/official_baseline_store.dart';
import 'package:apk_info_tool/utils/vector_to_svg.dart';
import 'package:apk_info_tool/utils/zip_helper.dart';
import 'package:apk_parser/apk_parser.dart' as apk_parser;
import 'package:apk_parser/apk_parser.dart'
    show
        ApkParseStage,
        HardeningObservation,
        ManifestParser,
        ReferenceCycleReport;
import 'package:path/path.dart' as path;
import 'aapt2_task.dart';
import 'parse_task.dart';
import 'xapk_info.dart';

enum IconCandidateType { bitmap, xmlVector }

/// 按文件头判断是否图片：混淆器会抹掉扩展名，唯一可靠的是 magic bytes。
///
/// 公开给测试，避免「PNG 但路径没有 .png」再次被当成非图片丢弃。
bool looksLikeImageBytes(Uint8List data) {
  if (data.length < 12) return false;
  bool startsWith(List<int> magic) {
    for (var i = 0; i < magic.length; i++) {
      if (data[i] != magic[i]) return false;
    }
    return true;
  }

  if (startsWith(const [0x89, 0x50, 0x4E, 0x47])) return true;
  if (startsWith(const [0xFF, 0xD8, 0xFF])) return true;
  if (startsWith(const [0x47, 0x49, 0x46, 0x38])) return true;
  if (startsWith(const [0x52, 0x49, 0x46, 0x46]) &&
      data[8] == 0x57 &&
      data[9] == 0x45 &&
      data[10] == 0x42 &&
      data[11] == 0x50) {
    return true;
  }
  return false;
}

class IconCandidate {
  final String path;
  final IconCandidateType type;
  final String? dpiLabel;
  final int? dpiValue;

  Image? renderedImage;
  Uint8List? rawBytes;

  IconCandidate({
    required this.path,
    required this.type,
    this.dpiLabel,
    this.dpiValue,
  });

  /// 从路径推断类型和 DPI，可选传入已知 DPI 值
  factory IconCandidate.fromPath(String entryPath, {int? knownDpi}) {
    final lower = entryPath.toLowerCase();
    final type = (lower.endsWith('.xml'))
        ? IconCandidateType.xmlVector
        : IconCandidateType.bitmap;

    String? dpiLabel;
    int? dpiValue;

    // 从路径目录名中提取 DPI（如 mipmap-xxxhdpi-v4/）
    final dpiMatch = RegExp(r'[/-](nodpi|anydpi(?:-v\d+)?|[a-z]*dpi)(?:[/-])')
        .firstMatch(lower);
    if (dpiMatch != null) {
      dpiLabel = dpiMatch.group(1);
      dpiValue = _dpiLabelToValue(dpiLabel);
    }

    // 如果路径中没找到 DPI，使用已知的 DPI 值
    if (dpiLabel == null && knownDpi != null) {
      dpiValue = knownDpi;
      dpiLabel = _dpiValueToLabel(knownDpi);
    }

    return IconCandidate(
      path: entryPath,
      type: type,
      dpiLabel: dpiLabel,
      dpiValue: dpiValue,
    );
  }

  /// 显示标签，包含文件名以便区分
  String get displayLabel {
    final fileName = path.split('/').last;
    final baseName = fileName.contains('.')
        ? fileName.substring(0, fileName.lastIndexOf('.'))
        : fileName;
    final dpiText = dpiLabel ?? '?';
    if (type == IconCandidateType.xmlVector) {
      return 'XML $baseName ($dpiText)';
    }
    final ext = fileName.contains('.')
        ? fileName.substring(fileName.lastIndexOf('.') + 1).toUpperCase()
        : '?';
    return '$ext $baseName ($dpiText)';
  }

  void dispose() {
    renderedImage?.dispose();
    renderedImage = null;
  }

  static int? _dpiLabelToValue(String? label) {
    if (label == null) return null;
    return switch (label) {
      'ldpi' => 120,
      'mdpi' => 160,
      'hdpi' => 240,
      'xhdpi' => 320,
      'xxhdpi' => 480,
      'xxxhdpi' => 640,
      'tvdpi' => 213,
      _ => null,
    };
  }

  static String? _dpiValueToLabel(int? value) {
    if (value == null) return null;
    return switch (value) {
      120 => 'ldpi',
      160 => 'mdpi',
      240 => 'hdpi',
      320 => 'xhdpi',
      480 => 'xxhdpi',
      640 => 'xxxhdpi',
      213 => 'tvdpi',
      _ => '${value}dpi',
    };
  }
}

bool _isArchiveApk(String apkPath) {
  final extension = path.extension(apkPath).toLowerCase();
  return extension == '.xapk' || extension == '.apkm' || extension == '.apks';
}

/// 路径是不是 AAB（含 `app.aab.1` 这类重名后缀）。
///
/// 不能只看 `path.extension`：下载器把重名文件存成 `app.aab.1` 时，扩展名是
/// `.1`，但内容仍然是 AAB。白名单已经接受这种路径，解析分支必须跟上，
/// 否则它会掉进 APK 流程并报「清单缺失」，层次就错了。
bool _isAabPath(String apkPath) {
  final lower = apkPath.toLowerCase();
  return lower.endsWith('.aab') || RegExp(r'\.aab(\.\d+)+$').hasMatch(lower);
}

String _archiveTypeFromExtension(String extension) {
  if (extension == '.apkm') return 'APKM';
  if (extension == '.apks') return 'APKS';
  return 'XAPK';
}

enum _ZipContentType { renamedApk, containsApks, notApk }

Future<_ZipContentType> _detectZipContentType(String zipPath) async {
  final zip = ZipHelper();
  try {
    if (!(await zip.open(zipPath)).isOk) return _ZipContentType.notApk;
    final files = zip.listFiles();

    // 检查 ZIP 根目录是否有 AndroidManifest.xml → 说明这是重命名的 APK（优先级最高）
    final hasRootManifest =
        files.any((f) => f.toLowerCase() == 'androidmanifest.xml');

    // 检查是否包含 .apk 文件
    final hasApkFiles = files.any((f) => f.toLowerCase().endsWith('.apk'));

    if (hasRootManifest) return _ZipContentType.renamedApk;
    if (hasApkFiles) return _ZipContentType.containsApks;
    return _ZipContentType.notApk;
  } finally {
    zip.close();
  }
}

final _kSplitAbiTokens = <String>{
  'armeabi',
  'armeabi_v7a',
  'arm64_v8a',
  'x86',
  'x86_64',
  'mips',
  'mips64',
};

final _kSplitDensityTokens = <String>{
  'ldpi',
  'mdpi',
  'hdpi',
  'xhdpi',
  'xxhdpi',
  'xxxhdpi',
  'tvdpi',
};

bool _looksLikeSplitAbi(String value) {
  if (_kSplitAbiTokens.contains(value)) return true;
  return value.contains('v7a') ||
      value.contains('v8a') ||
      value.contains('x86');
}

bool _looksLikeSplitDensity(String value) {
  if (_kSplitDensityTokens.contains(value)) return true;
  return value.endsWith('dpi');
}

final _kSplitLanguagePattern = RegExp(r'^[a-z]{2,3}(-r[a-z]{2})?$');

bool _looksLikeSplitLanguage(String value) {
  return _kSplitLanguagePattern.hasMatch(value);
}

bool _hasOnlyPlaceholderLocales(List<String> locales) {
  if (locales.isEmpty) return false;
  final normalized = locales.map((e) => e.trim().toLowerCase()).toList();
  return normalized.every((e) => e == '--_--' || e == '--');
}

void _inferLocalesAndAbisFromSplits(
  ApkInfo apkInfo,
  List<String> splitApks,
) {
  final needLocales =
      apkInfo.locales.isEmpty || _hasOnlyPlaceholderLocales(apkInfo.locales);
  final needAbis = apkInfo.nativeCodes.isEmpty;
  if (!needLocales && !needAbis) return;

  final locales = <String>[];
  final localesSeen = <String>{};
  final abis = <String>[];
  final abisSeen = <String>{};

  for (final entry in splitApks) {
    final baseName = path.basenameWithoutExtension(entry).toLowerCase();
    String? suffix;
    if (baseName.startsWith('split_config.')) {
      suffix = baseName.substring('split_config.'.length);
    } else if (baseName.startsWith('config.')) {
      suffix = baseName.substring('config.'.length);
    } else {
      continue;
    }

    if (suffix.isEmpty) continue;
    if (needAbis && _looksLikeSplitAbi(suffix)) {
      if (abisSeen.add(suffix)) abis.add(suffix);
      continue;
    }
    if (_looksLikeSplitDensity(suffix)) continue;
    if (needLocales && _looksLikeSplitLanguage(suffix)) {
      if (localesSeen.add(suffix)) locales.add(suffix);
    }
  }

  if (needLocales && locales.isNotEmpty) {
    apkInfo.locales = locales;
  }
  if (needAbis && abis.isNotEmpty) {
    apkInfo.nativeCodes = abis;
  }
}

String? _findBaseApkEntry(List<String> apkEntries) {
  if (apkEntries.isEmpty) return null;
  for (final entry in apkEntries) {
    final name = path.basename(entry).toLowerCase();
    if (name == 'base.apk' || name.endsWith('/base.apk')) {
      return entry;
    }
  }
  for (final entry in apkEntries) {
    final name = path.basename(entry).toLowerCase();
    if (!name.contains('config.')) {
      return entry;
    }
  }
  return apkEntries.first;
}

/// 归档容器层就打开失败，携带可供 UI 展示的具体原因。
///
/// 这里刻意抛异常而不是返回 `null`：`null` 会让「不是归档」「归档损坏」
/// 「命中解压预算」「IO 失败」四种情况全部退化成同一句「解析失败」，
/// 既掩盖真实原因，也让安全拒绝（解压预算）无法被单独呈现。
class ApkOpenException implements Exception {
  final apk_parser.ArchiveOpenResult result;
  final String filePath;

  /// 命中解压预算时的**具体原因**（哪个条目、多少字节、上限多少）；
  /// 其余失败原因为 `null`。
  final String? detail;

  ApkOpenException(this.result, this.filePath, {this.detail});

  @override
  String toString() => 'ApkOpenException($filePath): ${result.description}'
      '${detail == null ? '' : ' — $detail'}';
}

/// 解析被用户取消。
///
/// 单独成类型是为了让 UI 能区分「用户主动取消」与「解析失败」——
/// 前者不该弹错误提示。
class ApkParseCancelledException implements Exception {
  const ApkParseCancelledException();

  @override
  String toString() => 'ApkParseCancelledException';
}

Future<ApkInfo?> getApkInfo(
  String apk, {
  void Function(ApkParseStage stage)? onStage,
  void Function(CancellableParseTask task)? onTaskStarted,
}) async {
  log.info("getApkInfo: apk=[$apk] start");
  final apkInfo = ApkInfo();
  apkInfo.apkPath = apk;
  apkInfo.apkSize = File(apk).lengthSync();

  // ZIP 文件智能检测：区分重命名的 APK 和包含多个 APK 的压缩包
  final extension = path.extension(apk).toLowerCase();
  bool zipAsArchive = false;

  // AAB 单独一条路：它没有 manifest.json（不是 XAPK），也不能 adb install
  // （不是可分发的 APK 集合），所以必须在下面的 `.zip` 检测与
  // `_isArchiveApk` 分支**之前**拦下来。
  //
  // 也刻意不看 Config.parserEngine：aapt2 只认 AXML，而 AAB 的清单是
  // protobuf XML，外部工具读不了，只有内置解析器能解释它。
  if (_isAabPath(apk)) {
    return await _getAabInfo(apk, apkInfo, onStage: onStage);
  }

  if (extension == '.zip') {
    final zipType = await _detectZipContentType(apk);
    log.fine("getApkInfo: ZIP content type=$zipType");
    if (zipType == _ZipContentType.containsApks) {
      zipAsArchive = true;
    } else if (zipType == _ZipContentType.notApk) {
      log.warning("getApkInfo: ZIP file contains no APK content");
      return null;
    }
    // renamedApk: fall through to aapt2 direct parsing
  }

  // 检查是否为XAPK/APKM/APKS格式，或 ZIP 内含多个 APK
  if (_isArchiveApk(apk) || zipAsArchive) {
    log.fine("getApkInfo: parsing archive file (zipAsArchive=$zipAsArchive)");
    apkInfo.isXapk = true;
    apkInfo.archiveType =
        zipAsArchive ? 'ZIP' : _archiveTypeFromExtension(extension);

    final totalSw = Stopwatch()..start();
    var zipOpenMs = 0;
    var manifestMs = 0;
    var extractMs = 0;
    var aapt2Ms = 0;
    var parseMs = 0;
    var iconMs = 0;

    // XAPK/APKM/APKS 路径仍走 aapt2 子进程，阶段粒度只能到「打开容器 / 完成」。
    // 不为此编造中间阶段 —— 进度必须反映真实发生的事情。
    onStage?.call(ApkParseStage.openContainer);

    // 共享同一个 ZipHelper 实例，避免重复打开同一个大文件
    final zip = ZipHelper();
    Directory? tempDir;
    String? baseApkPath;
    XapkManifest? manifest;
    try {
      final zipOpenSw = Stopwatch()..start();
      final openResult = await zip.open(apk);
      if (!openResult.isOk) {
        log.warning(
            "getApkInfo: failed to open XAPK file: ${openResult.description}");
        throw ApkOpenException(openResult, apk,
            detail: zip.lastBudgetViolation);
      }
      zipOpenMs = zipOpenSw.elapsedMilliseconds;

      // 使用共享的 zip 实例解析清单（不再重新打开文件）
      final manifestSw = Stopwatch()..start();
      manifest = await parseXapkManifest(apk, sharedZip: zip);
      manifestMs = manifestSw.elapsedMilliseconds;

      apkInfo.archiveApks = zip.listFiles(extension: '.apk');
      apkInfo.obbFiles = zip.listFiles(extension: '.obb');

      // 优先加载打包文件自带的图标（xapk/apkm 自身携带的 icon）
      final iconSw = Stopwatch()..start();
      final xapkIcon =
          await loadXapkIcon(apk, iconPath: manifest?.icon, sharedZip: zip);
      if (xapkIcon != null) {
        apkInfo.mainIconImage = xapkIcon;
      }
      iconMs = iconSw.elapsedMilliseconds;

      final baseEntry = _findBaseApkEntry(apkInfo.archiveApks);
      if (baseEntry != null) {
        tempDir = await Directory.systemTemp.createTemp('apk_info_base');
        baseApkPath = path.join(tempDir.path, path.basename(baseEntry));
        final extractSw = Stopwatch()..start();
        final extracted = await zip.extractFile(baseEntry, baseApkPath);
        extractMs = extractSw.elapsedMilliseconds;
        if (extracted) {
          // 安全审计：分包安装包此前**完全没有审计** ——
          // `AndroidSecurityAudit` 的唯一生产调用点在只被内置引擎使用的
          // worker 里，而这条路径走 aapt2，其输出喂不了审计（审计要的是
          // `ApkMeta` + DEX 字节）。这里对刚提取出的 base APK 单独跑一次
          // 内置解析器把审计补上。
          //
          // **放在 aapt2 之前**：审计用内置解析器，不依赖 aapt2；放在后面
          // 会让「没装 aapt2」连带把审计也吞掉 —— 那正是本次要修的缺口。
          final splitPaths = <String>[];
          final seenNames = <String>{path.basename(baseEntry)};
          for (final entry in apkInfo.archiveApks) {
            if (entry == baseEntry || splitPaths.length >= 50) continue;
            final name = path.basename(entry);
            if (!seenNames.add(name)) continue;
            final splitPath = path.join(tempDir.path, name);
            if (await zip.extractFile(entry, splitPath)) {
              splitPaths.add(splitPath);
            }
          }
          apkInfo.securityResult = await _auditExtractedBaseApk(
            baseApkPath,
            splitApkPaths: splitPaths,
            // 包里声明的分包数与**实际提取/审计**的分包数分开：
            // 提取上限 50 时，剩下的分包不能因为没被提取就当不存在。
            splitDeclaredTotal: apkInfo.archiveApks.length - 1,
          );
          var builtinApplied = false;
          try {
            builtinApplied = await _applyBuiltInBaseMetadata(
              baseApkPath,
              apkInfo,
            );
          } catch (e) {
            log.warning('getApkInfo: builtin base parse failed: $e');
          }
          if (!builtinApplied) {
            try {
              final aaptPath = CommandTools.findAapt2Path();
              if (aaptPath == null || aaptPath.isEmpty) {
                throw Exception(t.parse.please_set_path(name: 'aapt2'));
              }
              final aapt2Sw = Stopwatch()..start();
              final result = await Aapt2Task.run(
                aaptPath,
                ['dump', 'badging', baseApkPath],
                onStarted: onTaskStarted,
              );
              aapt2Ms = aapt2Sw.elapsedMilliseconds;
              // 取消：不是失败，也不该继续走后面的图标加载。
              if (result.cancelled) {
                throw const ApkParseCancelledException();
              }
              if (result.isSuccess) {
                final originalPath = apkInfo.apkPath;
                apkInfo.apkPath = baseApkPath;
                final parseSw = Stopwatch()..start();
                parseApkInfoFromOutput(result.stdout.toString(), apkInfo);
                parseMs = parseSw.elapsedMilliseconds;
                // 仅在打包文件不包含图标时，才从 base APK 加载图标
                if (apkInfo.mainIconImage == null) {
                  iconSw
                    ..reset()
                    ..start();
                  final iconImage = await apkInfo.loadIcon();
                  if (iconImage != null) {
                    apkInfo.mainIconImage = iconImage;
                  }
                  iconMs += iconSw.elapsedMilliseconds;
                }
                apkInfo.apkPath = originalPath;
              }
            } on ApkParseCancelledException {
              // 用户取消不是「base APK 解析失败」—— 必须往上抛，否则会被记成
              // 一条无关的警告，然后继续走后面的图标加载，白等一场。
              rethrow;
            } catch (e) {
              // 走到这里说明内置解析也没成：两条路都失败，界面上会显示
              // 解析诊断，而不是把一个半空的包当成正常包。
              log.warning("getApkInfo: base APK parse failed: $e");
            }
          }
        }
      }

      if (manifest != null) {
        if (manifest.packageName?.isNotEmpty == true) {
          apkInfo.packageName = manifest.packageName;
        }
        if (manifest.versionCode != null && manifest.versionCode! > 0) {
          apkInfo.versionCode = manifest.versionCode;
        }
        if (manifest.versionName?.isNotEmpty == true) {
          apkInfo.versionName = manifest.versionName;
        }
        if (manifest.minSdkVersion != null && manifest.minSdkVersion! > 0) {
          apkInfo.sdkVersion = manifest.minSdkVersion;
        }
        if (manifest.targetSdkVersion != null &&
            manifest.targetSdkVersion! > 0) {
          apkInfo.targetSdkVersion = manifest.targetSdkVersion;
        }
        if (manifest.name?.isNotEmpty == true) {
          apkInfo.label = manifest.name;
          apkInfo.xapkName = manifest.name;
        }
        if (apkInfo.usesPermissions.isEmpty &&
            manifest.permissions.isNotEmpty) {
          apkInfo.usesPermissions = manifest.permissions;
        }
        if (manifest.splitConfigs.isNotEmpty) {
          apkInfo.splitConfigs = manifest.splitConfigs;
        }
        if (manifest.splitApks.isNotEmpty) {
          apkInfo.splitApks = manifest.splitApks.map((e) => e.file).toList();
        }
        if (manifest.totalSize != null && manifest.totalSize! > 0) {
          apkInfo.totalSize = manifest.totalSize;
        }
      }

      // 分包一致性校验：抽检若干分包，比对包名与 versionCode。
      //
      // 放在 manifest 补全**之后**：那时 apkInfo 的包名与版本已经取到最可靠
      // 的值（base APK 解析优先，XAPK manifest 兜底）。
      // 必须在 finally 之前 —— 分包要解压到 tempDir，而它随后就被删了。
      final temp = tempDir;
      final base = baseEntry;
      if (temp != null && base != null && apkInfo.archiveApks.length > 1) {
        apkInfo.splitConsistency = await _checkSplitConsistency(
          zip: zip,
          tempDirPath: temp.path,
          splitEntries: apkInfo.archiveApks.where((e) => e != base).toList(),
          basePackageName: apkInfo.packageName,
          baseVersionCode: apkInfo.versionCode,
        );
      }
    } finally {
      zip.close();
      if (tempDir != null && await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }

    if (apkInfo.splitApks.isEmpty) {
      apkInfo.splitApks = apkInfo.archiveApks;
    }
    _inferLocalesAndAbisFromSplits(apkInfo, apkInfo.splitApks);
    apkInfo.totalSize ??= apkInfo.apkSize;

    if (apkInfo.packageName == null &&
        apkInfo.versionName == null &&
        apkInfo.label == null &&
        apkInfo.archiveApks.isEmpty &&
        manifest == null) {
      log.warning("getApkInfo: failed to parse XAPK/APKM/APKS");
      return null;
    }

    totalSw.stop();
    onStage?.call(ApkParseStage.done);
    log.info(
        "[PERF] getApkInfo(archive): total=${totalSw.elapsedMilliseconds}ms"
        " | zip_open=${zipOpenMs}ms"
        " | xapk_manifest=${manifestMs}ms"
        " | zip_extract=${extractMs}ms"
        " | aapt2_badging=${aapt2Ms}ms"
        " | output_parse=${parseMs}ms"
        " | icon=${iconMs}ms");

    return apkInfo;
  }

  // 根据配置选择解析引擎
  if (Config.parserEngine.value == Config.kParserBuiltin) {
    return await _getApkInfoBuiltin(
      apk,
      apkInfo,
      onStage: onStage,
      onTaskStarted: onTaskStarted,
    );
  }

  // 原有的APK解析逻辑（aapt2）
  final aaptPath = CommandTools.findAapt2Path();
  if (aaptPath == null || aaptPath.isEmpty) {
    throw Exception(t.parse.please_set_path(name: 'aapt2'));
  }
  final totalSw = Stopwatch()..start();
  var aapt2BadgingMs = 0;
  var outputParseMs = 0;
  var iconMs = 0;

  try {
    final aapt2Sw = Stopwatch()..start();
    final result = await Aapt2Task.run(
      aaptPath,
      ['dump', 'badging', apk],
      onStarted: onTaskStarted,
    );
    aapt2BadgingMs = aapt2Sw.elapsedMilliseconds;

    if (result.cancelled) {
      throw const ApkParseCancelledException();
    }

    final exitCode = result.exitCode;
    log.fine("getApkInfo: aapt2 exitCode=$exitCode");

    if (result.isSuccess) {
      final parseSw = Stopwatch()..start();
      parseApkInfoFromOutput(result.stdout, apkInfo);
      outputParseMs = parseSw.elapsedMilliseconds;

      final iconSw = Stopwatch()..start();
      final iconImage = await apkInfo.loadIcon();
      if (iconImage != null) {
        apkInfo.mainIconImage ??= iconImage;
      }
      iconMs = iconSw.elapsedMilliseconds;

      // **aapt2 只给元数据**。安全分析走的是内建引擎（manifest + DEX +
      // 原生库），跟用哪个引擎读清单没有关系 —— 这里此前直接 `return`，
      // 于是把解析引擎设成 aapt2 的用户看到的是「安全 未检测」，还以为
      // 工具坏了（实测日志里 `getApkInfo: aapt2 exitCode=0` 之后没有任何
      // 审计记录）。
      if (Config.enableSecurityAudit.value) {
        final securitySw = Stopwatch()..start();
        try {
          apkInfo.securityResult = await _auditExtractedBaseApk(apk);
        } catch (e) {
          // 审计失败不能把整个解析拖垮：元数据已经拿到了，界面照样能显示。
          log.warning('getApkInfo(aapt2): security audit failed: $e');
        }
        log.info('getApkInfo(aapt2): security audit '
            '${securitySw.elapsedMilliseconds}ms '
            'findings=${apkInfo.securityResult?.findings.length}');
      }

      totalSw.stop();
      log.info("[PERF] getApkInfo: total=${totalSw.elapsedMilliseconds}ms"
          " | aapt2_badging=${aapt2BadgingMs}ms"
          " | output_parse=${outputParseMs}ms"
          " | icon=${iconMs}ms");

      return apkInfo;
    }
  } on ApkParseCancelledException {
    // 用户主动取消 —— 往上抛，让调用方与「解析失败」区分开。
    rethrow;
  } catch (e) {
    log.warning("getApkInfo: error=$e");
  }

  return null;
}

/// 用内置解析引擎解析。
///
/// 容器解析与资源表解析跑在**独立 isolate** 中（[ApkParseTask]）：
/// 这些是同步 CPU 密集计算，跑在主 isolate 上会让大 APK 冻住界面，而且
/// 无法取消。图标渲染必须留在主 isolate —— `ApkInfo` 持有 `dart:ui` 的
/// `Image`，不能跨 isolate 传递。

/// 用内置 `ApkReader` 解析 XAPK/APKM/APKS 的 base APK。
///
/// 分包容器的元数据此前只来自 `aapt2 dump badging`，于是没装 Android SDK
/// 的机器上分包包只剩 manifest.json 里那几个字段，图标与组件全缺。内置
/// 解析器本来就能读 APK，这里把它提到前面：**aapt2 从必需变成兜底**。
///
/// 返回 `false` 表示内置解析没拿到清单 —— 调用方仍可退回 aapt2。
Future<bool> _applyBuiltInBaseMetadata(
  String baseApkPath,
  ApkInfo apkInfo,
) async {
  final reader = apk_parser.ApkReader();
  try {
    final open = await reader.open(baseApkPath);
    if (!open.isOk) return false;
    final meta = await reader.parse();
    if (meta == null) return false;
    final originalPath = apkInfo.apkPath;
    apkInfo.apkPath = baseApkPath;
    _applyMetaToApkInfo(meta, apkInfo);
    if (apkInfo.mainIconImage == null) {
      // 图标渲染要 arsc 资源表：不预先交给渲染器，XML/自适应图标就只能
      // 依赖 aapt2 dump resources —— 那正是这里要摆脱的东西。
      final arsc = reader.arscParser?.getAllResources() ??
          const <int, apk_parser.ResourceInfo>{};
      if (arsc.isNotEmpty) apkInfo.arscResources = arsc;
      final icon = await apkInfo.loadIcon();
      apkInfo.arscResources = null;
      if (icon != null) apkInfo.mainIconImage = icon;
    }
    apkInfo.apkPath = originalPath;
    return true;
  } catch (e) {
    log.warning('_applyBuiltInBaseMetadata failed: $e');
    return false;
  } finally {
    reader.close();
  }
}

/// base 与 split 证书不一致：安装集合是拼凑的，属于事实级 P1。
SecurityFinding _splitCertMismatchFinding(String? packageId) {
  final id = packageId ?? 'unknown';
  return SecurityFinding(
    ruleId: 'ANDROID-SPLIT-CERT-MISMATCH',
    platform: SecurityPlatform.android,
    category: SecurityCategory.other,
    severity: SecuritySeverity.p1,
    confidence: SecurityConfidence.confirmed,
    finding: 'The base APK and at least one split APK are signed with '
        'different certificates ($id).',
    messageCode: 'split.cert_mismatch',
    messageArgs: {'packageId': id},
    evidence: [
      SecurityEvidence(
        source: SecurityEvidenceSource.other,
        location: id,
        detail: 'base and split signing certificate SHA-256 differ',
      ),
    ],
    recommendation: 'Android normally rejects such an installation set. '
        'Do not trust this package as a matching official set; re-download '
        'it from the official channel.',
    recommendationCode: 'split.cert_mismatch.review',
    limitation: 'A certificate mismatch proves the installation set is '
        'inconsistent; it does not by itself identify which split was '
        'tampered with.',
    limitationCode: 'split.cert_mismatch.limitation',
  );
}

/// 对已提取到磁盘的 base APK 单独跑一次安全审计。
///
/// 分包安装包（XAPK / APKM / APKS）此前**完全不跑安全审计**：审计的唯一
/// 生产调用点在只被内置引擎使用的 worker 里，而这条路径走 aapt2，其输出
/// 喂不了审计（审计要 `ApkMeta` + DEX 字节）。
///
/// 覆盖范围：**清单、权限与资源表取自 base APK**（分包清单不合并），但各分包
/// 自己的 DEX、原生库、资源字符串、签名证书与密封校验都参与分析（见
/// `docs/plans/2026-11-05-split-apk-audit.md`）。「分包清单未合并」这一点会作为
/// limitation 写进结果，避免把部分覆盖说成完整结论。
///
/// 失败时返回 `null` 而非抛异常：审计拿不到结果不该让整个解析失败，
/// 上层会把 `null` 呈现为「未执行」。
Future<SecurityAnalysisResult?> _auditExtractedBaseApk(
  String baseApkPath, {
  List<String> splitApkPaths = const [],
  int? splitDeclaredTotal,
}) async {
  final reader = apk_parser.ApkReader();
  final splitReaders = <apk_parser.ApkReader>[];
  final splitReadersByName = <String, apk_parser.ApkReader>{};
  var splitAudited = 0;
  try {
    final openResult = await reader.open(baseApkPath);
    if (!openResult.isOk) {
      log.warning(
          '_auditExtractedBaseApk: 打不开 base APK：${openResult.description}');
      return null;
    }
    final meta = await reader.parse();
    if (meta == null) {
      log.warning('_auditExtractedBaseApk: base APK 的 Manifest 未能解析');
      return null;
    }
    final dexEntries = <apk_parser.DexBytes>[
      for (final name in reader.listFiles(extension: '.dex'))
        if (reader.readFile(name) case final bytes?)
          apk_parser.DexBytes(name, bytes),
    ];
    final resourceStrings = _collectResourceStringsFrom(reader);
    final nativeCandidates = <({String name, int size})>[
      ...reader.listFilesWithSize(extension: '.so'),
    ];
    final baseCert = meta.signingSchemes?.signingCertificate;
    final baseCertSha =
        baseCert == null ? null : contentDigest('sha256', baseCert);
    var splitCertMismatch = false;
    final splitSeals = <({String label, SealCheck seal})>[];

    for (final splitPath in splitApkPaths) {
      final splitReader = apk_parser.ApkReader();
      try {
        final open = await splitReader.open(splitPath);
        if (!open.isOk) {
          splitReader.close();
          continue;
        }
        final splitMeta = await splitReader.parse();
        if (splitMeta == null) {
          splitReader.close();
          continue;
        }
        final label = path.basename(splitPath);
        splitAudited++;
        final splitCert = splitMeta.signingSchemes?.signingCertificate;
        final splitCertSha =
            splitCert == null ? null : contentDigest('sha256', splitCert);
        if (baseCertSha != null &&
            splitCertSha != null &&
            baseCertSha != splitCertSha) {
          splitCertMismatch = true;
        }
        final splitSeal = _checkSealForBase(splitReader, splitMeta, splitPath);
        if (splitSeal != null) {
          splitSeals.add((label: label, seal: splitSeal));
        }
        for (final name in splitReader.listFiles(extension: '.dex')) {
          final bytes = splitReader.readFile(name);
          if (bytes != null) {
            dexEntries.add(apk_parser.DexBytes('split:$label/$name', bytes));
          }
        }
        resourceStrings.addAll(_collectResourceStringsFrom(splitReader));
        for (final candidate
            in splitReader.listFilesWithSize(extension: '.so')) {
          nativeCandidates.add(
              (name: 'split:$label/${candidate.name}', size: candidate.size));
        }
        splitReaders.add(splitReader);
        splitReadersByName[label] = splitReader;
      } catch (e) {
        log.warning('_auditExtractedBaseApk: split $splitPath skipped: $e');
        splitReader.close();
      }
    }

    final nativeSelection =
        apk_parser.NativeSymbolScanner.selectLibraries(nativeCandidates);
    final nativeEntries = <apk_parser.NativeLibraryBytes>[];
    for (final name in nativeSelection.selected) {
      Uint8List? bytes;
      if (name.startsWith('split:')) {
        final slash = name.indexOf('/', 'split:'.length);
        if (slash > 0) {
          final splitName = name.substring('split:'.length, slash);
          final inner = name.substring(slash + 1);
          bytes = splitReadersByName[splitName]?.readFile(inner);
        }
      } else {
        bytes = reader.readFile(name);
      }
      if (bytes != null) {
        nativeEntries.add(apk_parser.NativeLibraryBytes(name, bytes));
      }
    }

    final entryFacts = reader.entryFacts();
    final inventory =
        apk_parser.AndroidArtifactInventoryScanner.scan(entryFacts);
    final ocrMarkerIds = {
      for (final marker in apk_parser.codeMarkers)
        if (marker.category == SecurityCategory.ocrImage) marker.id,
    };
    final methodScan = apk_parser.DexMethodScanner.scan(
      dexEntries,
      deepChainFrom: ocrMarkerIds,
      deepChainTo: apk_parser.AndroidSecurityAudit.uploadMarkerIds,
    );
    final loadGraph = apk_parser.AndroidLoadGraphScanner.scan(
      dexEntries: dexEntries,
      inventory: inventory,
      methodScan: methodScan,
    );
    final payloadProbe = _probePayloadsForBase(
      reader,
      inventory,
      splitReaders: splitReadersByName,
    );
    final certificate = meta.signingSchemes?.signingCertificate;
    final certSha256 =
        certificate == null ? null : contentDigest('sha256', certificate);
    final baseline = OfficialBaselineStore.matchAndroid(
      await OfficialBaselineStore.load(),
      packageId: meta.packageName,
      actualCertSha256: [if (certSha256 != null) certSha256],
    );
    final seal = _checkSealForBase(reader, meta, baseApkPath);

    final mergedSeal = _mergeSplitSeals(seal, splitSeals);
    final result = apk_parser.AndroidSecurityAudit.audit(
      meta: meta,
      dexEntries: dexEntries,
      manifestParsed: !meta.manifestUnparsed,
      manifestFailureReason: meta.manifestParseFailure,
      nativeEntries: nativeEntries,
      nativeLibraryTotal:
          apk_parser.NativeSymbolScanner.uniqueLibraryCount(nativeCandidates),
      nativeSkipped: nativeSelection.skipped,
      containerAnomalyNotes: [
        for (final obs in reader.scanHardeningSignals()) obs.asNote,
      ],
      arscEntryCount: reader.arscParser?.getAllResources().length,
      resourceStrings: resourceStrings,
      artifacts: inventory,
      loadGraph: loadGraph,
      payloadProbe: payloadProbe,
      methodScanResult: methodScan,
      splitTotal: splitDeclaredTotal ?? splitApkPaths.length,
      splitAudited: splitAudited,
      seal: mergedSeal,
      baseline: baseline,
    );
    if (splitCertMismatch) {
      return result
          .withFinding(_splitCertMismatchFinding(meta.packageName))
          .withLimitation(const AnalysisNote(
            'android.split_apk.cert_mismatch',
            'The base APK and at least one split APK are signed with different '
                'certificates. Android normally rejects such an installation '
                'set; do not trust this package as a matching official set.',
          ));
    }
    return result;
  } catch (e) {
    log.warning('_auditExtractedBaseApk failed: $e');
    return null;
  } finally {
    reader.close();
    for (final splitReader in splitReaders) {
      splitReader.close();
    }
  }
}

/// 见 `parse_task.dart` 的同名逻辑；这里保持同一口径，避免两条审计路径漂移。
List<String> _collectResourceStringsFrom(apk_parser.ApkReader reader) {
  final out = <String>[...?reader.arscParser?.globalStringPool?.strings];
  const textExtensions = {
    '.json',
    '.js',
    '.html',
    '.htm',
    '.txt',
    '.xml',
    '.css',
    '.properties',
    '.csv',
    '.md',
    '.yaml',
    '.yml',
    '.strings',
    '.plist',
    '.conf',
    '.ini',
  };
  var files = 0;
  var chars = out.fold<int>(0, (a, b) => a + b.length);
  for (final entry in reader.listFilesWithSize()) {
    if (files >= 64 || chars >= 2 * 1024 * 1024) break;
    final lower = entry.name.toLowerCase();
    if (!lower.startsWith('assets/') || entry.size <= 0) continue;
    if (entry.size > 2 * 1024 * 1024) continue;
    final dot = lower.lastIndexOf('.');
    if (dot >= 0 && !textExtensions.contains(lower.substring(dot))) continue;
    final bytes = reader.readFile(entry.name);
    if (bytes == null || bytes.isEmpty) continue;
    files++;
    for (final text
        in Utf8Strings.extract(bytes, minLength: 2, minCjkChars: 2)) {
      if (chars >= 2 * 1024 * 1024) break;
      out.add(text);
      chars += text.length;
    }
    for (final text
        in Utf16Strings.extract(bytes, minLength: 2, requireWide: true)) {
      if (chars >= 2 * 1024 * 1024) break;
      out.add(text);
      chars += text.length;
    }
  }
  return out;
}

/// 把 base 与 split 的密封校验合并成一份。
///
/// path 加 `split:<label>/` 前缀，避免不同分包的同名条目互相覆盖；
/// 任一 mismatch 都让汇总状态为 mismatch，这样 `ANDROID-APK-SEAL-MISMATCH`
/// 会照常产出 P1，并在证据里指出具体分包。
SealCheck? _mergeSplitSeals(
  SealCheck? base,
  List<({String label, SealCheck seal})> splits,
) {
  if (splits.isEmpty) return base;
  final checks = <SealEntryCheck>[
    ...?base?.checks,
    for (final entry in splits)
      for (final check in entry.seal.checks)
        SealEntryCheck(
          path: 'split:${entry.label}/${check.path}',
          state: check.state,
          algorithm: check.algorithm,
          expectedDigestPrefix: check.expectedDigestPrefix,
          actualDigestPrefix: check.actualDigestPrefix,
        ),
  ];
  final anyMismatch = (base?.state == SealState.mismatch) ||
      splits.any((entry) => entry.seal.state == SealState.mismatch);
  final scheme = base?.scheme ?? splits.first.seal.scheme;
  final notes = <String>{
    ...?base?.noteCodes,
    for (final entry in splits) ...entry.seal.noteCodes,
  }.toList()
    ..sort();
  return SealCheck(
    scheme: scheme,
    state: anyMismatch
        ? SealState.mismatch
        : (base?.state ?? splits.first.seal.state),
    entriesChecked: (base?.entriesChecked ?? 0) +
        splits.fold<int>(0, (sum, entry) => sum + entry.seal.entriesChecked),
    entriesTotal: (base?.entriesTotal ?? 0) +
        splits.fold<int>(0, (sum, entry) => sum + entry.seal.entriesTotal),
    checks: checks,
    noteCodes: notes,
  );
}

/// base APK 的载荷探测：与 `parse_task.dart` 同一套预算。
PayloadProbeResult _probePayloadsForBase(
  apk_parser.ApkReader reader,
  ArtifactInventory inventory, {
  Map<String, apk_parser.ApkReader> splitReaders = const {},
}) {
  const maxEntries = 64;
  const maxEntryBytes = 8 * 1024 * 1024;
  const headBytes = 4096;
  // 只解压到「够拿一个头部」为止。`PayloadProbe` 只消费前 4 KiB，
  // 整条读取会让 64 条 8 MiB 的资源包白解压 512 MiB。
  const probeBytes = 64 * 1024;
  final inputs = <PayloadProbeInput>[];
  var candidateCount = 0;
  var skipped = 0;
  for (final entry in inventory.entries) {
    final path = entry.path;
    final candidate = path.startsWith('assets/') ||
        entry.kind == ArtifactKind.dex ||
        entry.kind == ArtifactKind.assetArchive ||
        entry.kind == ArtifactKind.assetBinary ||
        entry.kind == ArtifactKind.script;
    if (!candidate) continue;
    candidateCount++;
    if (inputs.length >= maxEntries) {
      skipped++;
      continue;
    }
    if (entry.sizeBytes <= 0 || entry.sizeBytes > maxEntryBytes) {
      skipped++;
      continue;
    }
    var source = reader;
    var sourcePath = path;
    if (path.startsWith('split:')) {
      final slash = path.indexOf('/', 'split:'.length);
      if (slash <= 0) {
        skipped++;
        continue;
      }
      final label = path.substring('split:'.length, slash);
      source = splitReaders[label] ?? reader;
      if (source == reader) {
        skipped++;
        continue;
      }
      sourcePath = path.substring(slash + 1);
    }
    final bytes = source.readFilePrefix(sourcePath, maxBytes: probeBytes);
    if (bytes == null || bytes.isEmpty) {
      skipped++;
      continue;
    }
    final head =
        bytes.length <= headBytes ? bytes : bytes.sublist(0, headBytes);
    final dot = path.lastIndexOf('.');
    inputs.add(PayloadProbeInput(
      path: path,
      // 用**声明**大小：与 `PayloadProbe` 的注释一致（中央目录可伪造，
      // 信号里标注来源是「声明」）。此前传的是解压后的实际长度。
      sizeBytes: entry.sizeBytes,
      headBytes: head,
      declaredExtension: dot > 0 ? path.substring(dot).toLowerCase() : null,
    ));
  }
  final scanned = apk_parser.PayloadProbe.scan(inputs);
  if (skipped == 0 && candidateCount == inputs.length) return scanned;
  return PayloadProbeResult(
    signals: scanned.signals,
    entriesProbed: scanned.entriesProbed,
    entriesTotal: candidateCount,
    complete: false,
    noteCodes: [...scanned.noteCodes, 'payload.candidates_skipped']..sort(),
  );
}

/// base APK 的密封校验：有 v2 优先 v2，否则 v1。
SealCheck? _checkSealForBase(
  apk_parser.ApkReader reader,
  apk_parser.ApkMeta meta,
  String path,
) {
  final schemes = meta.signingSchemes;
  if (schemes != null && schemes.hasV2 && schemes.v2Value != null) {
    RandomAccessFile? raf;
    try {
      raf = File(path).openSync();
      final length = raf.lengthSync();
      return apk_parser.ApkSealCheck.checkV2(
        schemes: schemes,
        fileLength: length,
        digest: contentDigest,
        read: (offset, count) {
          if (offset < 0 || count <= 0 || offset + count > length) {
            return Uint8List(0);
          }
          raf!.setPositionSync(offset);
          return raf.readSync(count);
        },
      );
    } catch (_) {
      // 退回 v1。
    } finally {
      raf?.closeSync();
    }
  }
  final archive = reader.archive;
  if (archive == null) return null;
  return apk_parser.ApkSealCheck.check(archive: archive, digest: contentDigest);
}

/// 分包一致性校验的结果。
///
/// **「发现的不一致」与「这次查了多少」必须分开**：前者是结论，后者是覆盖
/// 范围。混在一个字符串列表里，下游只能靠猜来区分 —— 截断说明会被当成一条
/// 异常报给用户，而真正的不一致也可能被当成说明忽略掉。
class SplitConsistencyReport {
  /// 实际发现的问题：包名 / versionCode 与 base 不符，或分包读不出来。
  final List<String> issues;

  /// 本次实际尝试比对的分包数（不含 base）。
  final int checkedCount;

  /// 分包总数（不含 base）。
  final int totalCount;

  const SplitConsistencyReport({
    this.issues = const [],
    this.checkedCount = 0,
    this.totalCount = 0,
  });

  /// 是否因为抽检上限而没查完。
  bool get isTruncated => checkedCount < totalCount;
}

/// 抽检分包的包名与 versionCode 是否与 base 一致。
///
/// **只比对这两项**：不一致意味着安装集合是拼凑的，是最值得报的异常。
/// `minSdk` / `targetSdk` 允许分包间有差异（工具链会为不同 ABI 生成不同的
/// 值），报出来只会是噪声。
///
/// 签名身份**不做**逐分包比对 —— 那要对每个分包跑一次 `apksigner`，开销远超
/// 收益，而 base 的签名结论已经给出。
///
/// 抽检有上限：大 XAPK 可能有几十个分包，逐个解压太慢。截断时如实报告查了
/// 多少、共多少，不假装查完了。
Future<SplitConsistencyReport> _checkSplitConsistency({
  required ZipHelper zip,
  required String tempDirPath,
  required List<String> splitEntries,
  required String? basePackageName,
  required int? baseVersionCode,
}) async {
  const maxSplitsToCheck = 8;
  final issues = <String>[];
  final attempted = splitEntries.take(maxSplitsToCheck).toList();

  for (final entry in attempted) {
    final name = path.basename(entry);
    final splitPath = path.join(tempDirPath, name);
    try {
      // 解压失败也必须留下记录：静默 `continue` 等于告诉用户「这个分包比对
      // 过了」，而实际根本没读到它。
      if (!await zip.extractFile(entry, splitPath)) {
        issues.add('分包 $name 解压失败，未能比对。');
        continue;
      }

      final splitZip = ZipHelper();
      try {
        final openResult = await splitZip.open(splitPath);
        if (!openResult.isOk) {
          issues.add('分包 $name 打不开（${openResult.description}）。');
          continue;
        }
        final manifestBytes =
            await splitZip.readFileContent('AndroidManifest.xml');
        if (manifestBytes == null) {
          issues.add('分包 $name 里没有 AndroidManifest.xml。');
          continue;
        }

        final splitMeta = ManifestParser.parse(manifestBytes);
        if (basePackageName != null &&
            splitMeta.packageName != null &&
            splitMeta.packageName != basePackageName) {
          issues.add(
            '分包 $name 的包名是 ${splitMeta.packageName}，'
            '与 base 的 $basePackageName 不一致。',
          );
        }
        if (baseVersionCode != null &&
            splitMeta.versionCode != null &&
            splitMeta.versionCode != baseVersionCode) {
          issues.add(
            '分包 $name 的 versionCode 是 ${splitMeta.versionCode}，'
            '与 base 的 $baseVersionCode 不一致。',
          );
        }
      } finally {
        splitZip.close();
      }
    } catch (e) {
      log.warning('_checkSplitConsistency: $entry failed: $e');
      issues.add('分包 $name 解析失败（$e）。');
    }
  }

  return SplitConsistencyReport(
    issues: issues,
    checkedCount: attempted.length,
    totalCount: splitEntries.length,
  );
}

/// 解析 AAB（Android App Bundle）。
///
/// AAB 与 APK 的差别不只是「多一层目录」：它没有根级清单、没有
/// `resources.arsc`、也没有 APK Signing Block，因此不能进 `parse_task` 的
/// APK 流程。这里只做三件事：解包条目、读 proto 清单、读 `resources.pb`。
///
/// 失败也返回 [ApkInfo] 而不是 null —— 调用方把 null 当成「用户选错了
/// 文件」，而这里的失败是「文件存在但读不了」，两者必须能分开。
Future<ApkInfo> _getAabInfo(
  String apk,
  ApkInfo apkInfo, {
  void Function(ApkParseStage stage)? onStage,
}) async {
  apkInfo.archiveType = 'AAB';
  // AAB 是分发格式，不能安装；isXapk 保持 false，界面据此关闭签名、原生库、
  // 分包区块 —— 这些区块对 AAB 本来就不适用（它没有根级签名/清单/dex）。
  onStage?.call(ApkParseStage.openContainer);

  final reader = apk_parser.AabReader();
  final info = await reader.read(apk);
  if (info == null) {
    apkInfo.parseFailureReason =
        reader.lastFailure ?? 'the AAB archive could not be opened';
    apkInfo.totalSize = apkInfo.apkSize;
    onStage?.call(ApkParseStage.done);
    return apkInfo;
  }

  apkInfo.packageName = info.packageName;
  apkInfo.versionCode = info.versionCode;
  apkInfo.versionName = info.versionName;
  // AabInfo 用 minSdkVersion 这个名字；ApkInfo 的历史字段叫 sdkVersion。
  apkInfo.sdkVersion = info.minSdkVersion;
  apkInfo.targetSdkVersion = info.targetSdkVersion;
  apkInfo.label = info.label;
  apkInfo.labels.addAll(info.labels);
  apkInfo.icons.addAll(info.iconPaths);
  apkInfo.mainIconPath = info.mainIconPath;
  apkInfo.nativeCodes = List<String>.of(info.structure.abis);
  apkInfo.locales = List<String>.of(info.locales);
  apkInfo.densities =
      info.densities.map((density) => '$density').toList(growable: true);
  apkInfo.structure = info.structure;
  apkInfo.totalSize = apkInfo.apkSize;

  // AAB 的清单与 APK 根级清单同构，只是位于 `base/manifest/` 下。这些字段
  // 读得到就如实填，读不到保持空 —— 界面据此显示而不是靠「AAB 所以没有」
  // 的假设。
  apkInfo.usesPermissions = List<String>.of(info.usesPermissions);
  apkInfo.components = List<apk_parser.AndroidComponent>.of(info.components);
  apkInfo.userFeatures = [
    for (final feature in info.features)
      if (feature.required) feature.name,
  ];
  apkInfo.userFeaturesNotRequired = [
    for (final feature in info.features)
      if (!feature.required) feature.name,
  ];
  apkInfo.applicationDebuggable = info.applicationDebuggable;
  apkInfo.compileSdkVersion = info.compileSdkVersion;

  // 只有清单本身读出来时，字段才有来源可言；否则保持 unknown。
  if (info.failureReason == null) {
    apkInfo.manifestSource = FieldSource.builtinParser;
  }
  apkInfo.parseFailureReason = info.failureReason;
  // resources.pb 失败是「部分成功」：清单字段仍然可信，只有 label / icon /
  // versionName 的引用解不出来。单独记录原因，不能混进 parseFailureReason
  // （那会让诊断说成「AndroidManifest.xml 读不出来」，层次就错了）。
  apkInfo.aabResourceFailure = info.resourceFailure;

  if (info.failureReason == null) {
    try {
      // AAB 本身就是 ZIP，位图图标可以从条目路径直接解码；proto XML 图标
      // 没有 AXML 的结构，渲染器会失败并写入 iconResolutionNotes。
      final icon = await apkInfo.loadIcon();
      if (icon != null) apkInfo.mainIconImage ??= icon;
    } catch (e) {
      // 图标只是展示层信息，失败不能反过来毁掉已经读到的清单。
      log.warning('_getAabInfo: 图标加载失败: $e');
    }
  }

  onStage?.call(ApkParseStage.done);
  return apkInfo;
}

Future<ApkInfo?> _getApkInfoBuiltin(
  String apk,
  ApkInfo apkInfo, {
  void Function(ApkParseStage stage)? onStage,
  void Function(ApkParseTask task)? onTaskStarted,
}) async {
  final totalSw = Stopwatch()..start();

  final baselineDb = await OfficialBaselineStore.load();
  final task = await ApkParseTask.start(apk, baselineDb: baselineDb);
  onTaskStarted?.call(task);

  ParsedApkData? parsed;
  var cancelled = false;
  // Manifest 读不出来时，worker 仍会回传一个只含局限说明的审计结果。
  // 这两个变量负责把它接住 —— 早先这里直接 `return null`，于是「审计跑了
  // 但什么都查不到」这件事在界面上完全不可见。
  String? parseFailureReason;
  SecurityAnalysisResult? failedSecurity;

  await for (final event in task.events) {
    switch (event) {
      case ParseStageReached(:final stage):
        onStage?.call(stage);
      case ParseOpenFailed(:final result, :final detail):
        log.warning(
            "_getApkInfoBuiltin: failed to open APK: ${result.description}"
            '${detail == null ? '' : ' — $detail'}');
        throw ApkOpenException(result, apk, detail: detail);
      case ParseFailed(:final reason, :final security):
        log.warning("_getApkInfoBuiltin: parse failed: $reason");
        parseFailureReason = reason;
        failedSecurity = security;
      case ParseSucceeded(:final data):
        parsed = data;
      case ParseCancelled():
        cancelled = true;
    }
  }

  if (cancelled) {
    log.info("_getApkInfoBuiltin: cancelled by user");
    throw ApkParseCancelledException();
  }

  final data = parsed;
  if (data == null) {
    if (parseFailureReason != null) {
      // Manifest 没读出来。**不返回 null** —— 那样调用方连「审计没跑成」
      // 都看不到，界面上安全 Tab 会是空白。改为把局限说明挂上后返回，
      // 由上层检查 `parseFailureReason` 决定呈现方式（仍显示解析失败）。
      apkInfo.parseFailureReason = parseFailureReason;
      apkInfo.securityResult = failedSecurity;
      return apkInfo;
    }
    log.warning("_getApkInfoBuiltin: worker produced no result");
    return null;
  }

  _applyMetaToApkInfo(data.meta, apkInfo);
  apkInfo.manifestSource = FieldSource.builtinParser;
  apkInfo.hardeningObservations = data.hardeningObservations;
  apkInfo.structure = data.structure;
  apkInfo.resourceReferenceCycles = data.referenceCycles;
  apkInfo.originalText = _generateTextInfo(data.meta);
  apkInfo.securityResult = data.security;

  // 导出 arsc 资源表数据供图标渲染器使用（替代 aapt2 dump resources）。
  // 渲染完成后立即释放 —— 资源表在大 APK 上可能占用可观内存。
  if (data.arscResources.isNotEmpty) {
    apkInfo.arscResources = data.arscResources;
  }
  final iconSw = Stopwatch()..start();
  final iconImage = await apkInfo.loadIcon();
  if (iconImage != null) {
    apkInfo.mainIconImage ??= iconImage;
  }
  apkInfo.arscResources = null;
  final iconMs = iconSw.elapsedMilliseconds;

  totalSw.stop();
  // worker 内部分段 + 差值的含义：
  // `total - workerSum - icon` 就是 isolate 启动与结果跨 isolate 传输的成本。
  // 没有这一段的话，「Windows 上慢」只能看到一个总数，分不清是解压、
  // DEX 扫描还是封签 —— 那正是这个字段存在的理由。
  final stages = data.stageTimings;
  // `parallelIsolates` 是开关不是耗时，不能算进总和。
  final workerSum = stages.entries
      .where((e) => e.key != 'parallelIsolates')
      .fold<int>(0, (sum, e) => sum + e.value);
  final overheadMs = totalSw.elapsedMilliseconds - workerSum - iconMs;
  log.info("[PERF] getApkInfo(builtin): total=${totalSw.elapsedMilliseconds}ms"
      " | icon=${iconMs}ms"
      " | worker=${workerSum}ms"
      ' [${stages.entries.map((e) => '${e.key}=${e.value}').join(' ')}]'
      " | spawn+transfer=${overheadMs}ms");

  return apkInfo;
}

void _applyMetaToApkInfo(apk_parser.ApkMeta meta, ApkInfo apkInfo) {
  apkInfo.packageName = meta.packageName;
  apkInfo.versionCode = meta.versionCode;
  apkInfo.versionName = meta.versionName;
  apkInfo.sdkVersion = meta.minSdkVersion;
  apkInfo.targetSdkVersion = meta.targetSdkVersion;
  apkInfo.maxSdkVersion = meta.maxSdkVersion;
  apkInfo.applicationDebuggable = meta.applicationDebuggable;
  apkInfo.components = List.of(meta.components);
  apkInfo.compileSdkVersion = meta.compileSdkVersion;
  apkInfo.compileSdkVersionCodename = meta.compileSdkVersionCodename;
  apkInfo.platformBuildVersionName = meta.platformBuildVersionName;
  apkInfo.platformBuildVersionCode = meta.platformBuildVersionCode;
  apkInfo.label = meta.label;
  apkInfo.labels = meta.labels;
  apkInfo.usesPermissions = meta.permissions;
  apkInfo.userFeatures = meta.features;
  apkInfo.userFeaturesNotRequired = meta.featuresNotRequired;
  apkInfo.supportsScreens = meta.screenSizes;
  apkInfo.nativeCodes = meta.nativeCodes;
  apkInfo.locales = meta.locales;
  apkInfo.densities = meta.densities.map((d) => d.toString()).toList();
  apkInfo.hasNightMode = meta.hasNightMode;
  apkInfo.uiModeTypes = meta.uiModeTypes;
  apkInfo.icpFilings = List.of(meta.icpFilings);

  // 从 arsc 解析的图标路径填充 icons map
  meta.iconPaths.forEach((dpi, iconPath) {
    apkInfo.icons[dpi.toString()] = iconPath;
  });

  if (meta.applicationIcon != null) {
    if (meta.applicationIcon!.startsWith('@res/0x') &&
        meta.iconPaths.isNotEmpty) {
      // 使用已解析的图标路径替代资源引用，避免重复候选
      final sorted = meta.iconPaths.entries.toList()
        ..sort((a, b) => b.key.compareTo(a.key));
      apkInfo.mainIconPath = sorted.first.value;
    } else {
      apkInfo.mainIconPath = meta.applicationIcon;
    }
  }

  if (meta.launchableActivities.isNotEmpty) {
    apkInfo.launchableActivity = meta.launchableActivities
        .map((a) => Component(name: a.name, label: a.label, icon: a.icon))
        .toList();
  }
  if (meta.applicationName != null) {
    apkInfo.application.name = meta.applicationName;
    apkInfo.application.label = meta.label;
    apkInfo.application.icon = meta.applicationIcon;
  }
}

/// 将 ApkMeta 格式化为 aapt2 dump badging 风格文本
String _generateTextInfo(apk_parser.ApkMeta meta) {
  final sb = StringBuffer();

  // package
  sb.writeln("package: name='${meta.packageName ?? ''}' "
      "versionCode='${meta.versionCode ?? ''}' "
      "versionName='${meta.versionName ?? ''}' "
      "compileSdkVersion='${meta.compileSdkVersion ?? ''}' "
      "compileSdkVersionCodename='${meta.compileSdkVersionCodename ?? ''}'");

  // SDK versions
  if (meta.minSdkVersion != null) {
    sb.writeln("sdkVersion:'${meta.minSdkVersion}'");
  }
  if (meta.targetSdkVersion != null) {
    sb.writeln("targetSdkVersion:'${meta.targetSdkVersion}'");
  }

  // application labels
  if (meta.label != null) {
    sb.writeln("application-label:'${meta.label}'");
  }
  for (final entry in meta.labels.entries) {
    sb.writeln("application-label-${entry.key}:'${entry.value}'");
  }

  // application icons
  for (final entry in meta.iconPaths.entries) {
    sb.writeln("application-icon-${entry.key}:'${entry.value}'");
  }

  // application
  sb.writeln("application: label='${meta.label ?? ''}' "
      "icon='${meta.applicationIcon ?? ''}'");

  // launchable activities
  for (final activity in meta.launchableActivities) {
    sb.writeln("launchable-activity: name='${activity.name ?? ''}' "
        "label='${activity.label ?? ''}' icon='${activity.icon ?? ''}'");
  }

  // permissions
  for (final perm in meta.permissions) {
    sb.writeln("uses-permission: name='$perm'");
  }

  // features
  for (final feature in meta.features) {
    sb.writeln("uses-feature: name='$feature'");
  }
  for (final feature in meta.featuresNotRequired) {
    sb.writeln("uses-feature-not-required: name='$feature'");
  }

  // supports-screens
  if (meta.screenSizes.isNotEmpty) {
    sb.writeln(
        "supports-screens: ${meta.screenSizes.map((s) => "'$s'").join(' ')}");
  }

  // locales
  final localeStrs = meta.locales.map((l) => "'$l'").join(' ');
  sb.writeln("locales: '--_--' $localeStrs");

  // densities
  if (meta.densities.isNotEmpty) {
    sb.writeln("densities: ${meta.densities.map((d) => "'$d'").join(' ')}");
  }

  // 夜间模式资源（aapt2 dump badging 不输出这一项，由内置解析器补上）
  if (meta.hasNightMode != null) {
    sb.writeln('night-mode-resources: ${meta.hasNightMode!}');
  }

  // uiMode 设备类型（3=车载 4=电视 6=手表）
  if (meta.uiModeTypes.isNotEmpty) {
    sb.writeln(
        "ui-mode-types: ${meta.uiModeTypes.map((t) => "'$t'").join(' ')}");
  }

  // native code
  if (meta.nativeCodes.isNotEmpty) {
    sb.writeln("native-code: ${meta.nativeCodes.map((n) => "'$n'").join(' ')}");
  }

  return sb.toString();
}

void parseApkInfoFromOutput(String output, ApkInfo apkInfo) {
  // 两条 aapt2 路径（XAPK 的 base APK、以及纯 aapt2 分支）都经过这里，
  // 因此来源标注放在这一处即可，且位置准确 —— 这里解析的正是 aapt2 的输出。
  apkInfo.manifestSource = FieldSource.aapt2;
  apkInfo.originalText = output;
  final lines = output.split("\n");
  for (final (index, item) in lines.indexed) {
    log.finer("parseApkInfoFromOutput: [$index] $item");
    apkInfo.parseLine(item);
  }
  log.fine("parseApkInfoFromOutput: apkInfo=$apkInfo");
}

final _kNoneSingleQuotePattern = RegExp(r"[^']");

extension StringExt on String {
  // 去除前后的单引号
  String trimSQ() {
    final start = indexOf(_kNoneSingleQuotePattern);
    if (start < 0) return '';
    final end = lastIndexOf(_kNoneSingleQuotePattern);
    if (end < start) return '';
    return substring(start, end + 1);
  }
}

class ApkInfo {
  String apkPath = "";
  int apkSize = 0;
  bool isXapk = false; // 是否为XAPK格式
  String? archiveType; // XAPK/APKM/APKS

  /// Builtin 解析器的资源表数据（临时字段，用于图标渲染，渲染后清除）
  Map<int, apk_parser.ResourceInfo>? arscResources;

  String? packageName;
  int? versionCode;
  String? versionName;
  String? platformBuildVersionName;
  int? platformBuildVersionCode;
  int? compileSdkVersion;
  String? compileSdkVersionCodename;
  int? sdkVersion;
  int? targetSdkVersion;

  /// `<uses-sdk android:maxSdkVersion>`。绝大多数应用不声明，此时为 `null`。
  int? maxSdkVersion;

  /// `<application android:debuggable>`。未声明时为 `null`（不等于 `false`）。
  bool? applicationDebuggable;

  /// manifest 中声明的全部组件（activity / service / receiver / provider
  /// 等），含 `exported` 与 `permission` 声明。
  List<apk_parser.AndroidComponent> components = [];

  /// manifest 字段的来源。
  ///
  /// 由各解析分支**如实填写**：内置引擎写 [FieldSource.builtinParser]，
  /// XAPK / aapt2 分支写 [FieldSource.aapt2]。猜错会让排查找错方向，
  /// 因此宁可留 [FieldSource.unknown] 也不臆测。
  FieldSource manifestSource = FieldSource.unknown;

  /// 容器结构上观察到的加固线索（只描述事实，不含厂商判定）。
  List<HardeningObservation> hardeningObservations = [];

  /// 容器结构概览（DEX 数量、原生库、ABI、顶层目录、解压后总字节数）。
  apk_parser.ContainerStructure structure =
      const apk_parser.ContainerStructure();
  String? label;
  String? mainIconPath; // 主图标路径
  /// **ICP 备案号**（工信部要求应用在界面展示的那一串）。
  ///
  /// 由内置解析器从 `resources.arsc` 的字符串池里扫出来（见 `IcpFilingScanner`）。
  /// 走 aapt2 的分包路径拿不到它 —— 那条路不解析 arsc，此时是空列表，
  /// 界面据此**不显示这一行**（而不是显示一个空值）。
  List<String> icpFilings = [];

  Image? mainIconImage;
  List<IconCandidate> iconCandidates = [];
  Map<String, String> labels = {};
  List<String> usesPermissions = [];
  Map<String, String> icons = {};
  Component application = Component();
  List<Component> launchableActivity = [];
  List<String> userFeatures = [];
  List<String> userFeaturesNotRequired = [];
  List<String> userImpliedFeatures = [];
  List<String> supportsScreens = [];
  List<String> locales = [];
  List<String> densities = [];
  bool? supportsAnyDensity;
  List<String> nativeCodes = [];

  /// 资源表里是否有夜间模式变体；`null` 表示**没读到资源表**。
  ///
  /// 只有内置解析器会填这一项。aapt2 的 `dump badging` 输出里没有这个字段，
  /// 分包安装包（XAPK / APKM / APKS）走 aapt2 路径，因此保持 `null` ——
  /// 界面上必须与「没有夜间资源」区分开。
  bool? hasNightMode;

  /// 资源表里出现过的 `uiMode` 设备类型，已排序。
  ///
  /// 稳定标识符（`car` / `television` / `watch` …）。与 [hasNightMode] 一样
  /// 只有内置解析器会填。
  List<String> uiModeTypes = [];

  /// 资源引用图的环检测结果；`null` 表示**没查**（内置引擎之外没有资源表）。
  ///
  /// `null` 与「查了、没有环」必须分开：前者是我们没查，后者是查过没问题。
  ReferenceCycleReport? resourceReferenceCycles;

  /// 图标渲染过程中遇到的、需要向用户解释的问题（如资源引用成环）。
  ///
  /// 存在的理由：图标渲染失败时会回退到「没有图标」，而**回退必须能解释** ——
  /// 否则用户看到的是一个空白，分不清「这个包没有图标」与「我们没画出来」。
  List<String> iconResolutionNotes = [];

  List<String> others = [];

  // 文件哈希值
  String? md5Hash;
  String? sha1Hash;

  // XAPK 相关信息
  String? xapkName;
  List<String> splitConfigs = [];
  List<String> splitApks = [];
  List<String> archiveApks = [];
  List<String> obbFiles = [];
  int? totalSize;

  // 原始文本
  String originalText = "";

  /// 安全检测分析结果（V1.1）。
  ///
  /// `null` 表示未启用，或当前解析路径未产出安全分析
  ///（例如 aapt2 路径信息不完整）。
  SecurityAnalysisResult? securityResult;

  /// Manifest 解析失败的原因；成功时为 `null`。
  ///
  /// 与 `securityResult == null` 是**两件事**：
  /// - 本字段非 `null` → Manifest 没读出来，安全审计跑了但只能给局限说明；
  /// - `securityResult == null` → 审计压根没跑（未启用 / 该路径不产出）。
  ///
  /// 分开是因为界面上必须能区分「没查到」与「没查」。
  String? parseFailureReason;

  /// AAB 的 `base/resources.pb` 读不出来 / 解析失败的原因。
  ///
  /// 与 [parseFailureReason] 分开：资源表失败时清单字段（包名、版本、
  /// minSdk…）**仍然可信**，只是 label / icon / versionName 的引用解析不出来。
  /// 混进 parseFailureReason 会让诊断误报成「Manifest 读不出来」。
  String? aabResourceFailure;

  /// 分包（XAPK / APKM / APKS）一致性校验的结果。
  ///
  /// `null` 表示**没查**（单 APK，或没有可用的解包目录），与「查了、没发现
  /// 问题」（`issues` 为空）是两件必须分开的事。
  SplitConsistencyReport? splitConsistency;

  /// 由解析结果派生的诊断记录。
  ///
  /// 只放**解析层面**的事实（清单读不出来、分包不一致、抽检截断）。
  /// 安全发现不在这里 —— 它们有自己的模型与卡片，混进来会把「解析诊断」
  /// 变成第二个安全列表。
  ///
  /// 这个方法的存在是为了让 Android 侧也有诊断产出者：此前
  /// `AnalysisBuilder.buildAndroid` 从不接收 `diagnostics`，于是详情页的
  /// 「解析诊断」卡片与导出的报告里**永远是空的** —— 而「没读到」与
  /// 「没有可说的」必须分得开，那条链路断在这里就等于把前者说成了后者。
  List<AnalysisDiagnostic> get diagnostics {
    final out = <AnalysisDiagnostic>[];

    final failure = parseFailureReason;
    if (failure != null) {
      out.add(AnalysisDiagnostic.error(
        'android.manifest_unparsed',
        // message 是**英文回退**（本地化由 messageArgs + AnalysisDiagnosticText
        // 负责）。此前这里写的是中文句子，于是英文 / 日文 / 韩文报告里混进中文。
        'AndroidManifest.xml could not be parsed: $failure',
        messageArgs: {'failure': failure},
        source: manifestSource,
      ));
    }

    // AAB 资源表失败：清单读出来了，但 label / icon 的引用没有落点。
    // 单独一条诊断，避免与「清单读不出来」混为一谈。
    final aabResource = aabResourceFailure;
    if (aabResource != null) {
      out.add(AnalysisDiagnostic.warning(
        'android.aab_resources_unresolved',
        'The AAB resource table could not be resolved: $aabResource. '
            'Label, icon and version name references may be missing.',
        messageArgs: {'failure': aabResource},
        source: FieldSource.builtinParser,
      ));
    }

    final split = splitConsistency;
    if (split != null) {
      for (final issue in split.issues) {
        out.add(AnalysisDiagnostic.warning(
          'android.split_inconsistent',
          issue,
          source: FieldSource.builtinParser,
        ));
      }
      if (split.isTruncated) {
        out.add(AnalysisDiagnostic.info(
          'android.split_sampling_truncated',
          'Split consistency was sampled on ${split.checkedCount} of '
              '${split.totalCount} splits; the rest were not compared.',
          messageArgs: {
            'checked': split.checkedCount,
            'total': split.totalCount,
          },
          source: FieldSource.builtinParser,
        ));
      }
    }

    // 资源引用环。`aapt2` 产出的表里不可能有环，因此「有环」是一条实打实的
    // 结构异常 —— 但那不等于「恶意」，措辞上只说事实与影响。
    final cycles = resourceReferenceCycles;
    if (cycles != null && cycles.cycles.isNotEmpty) {
      for (final cycle in cycles.cycles) {
        out.add(AnalysisDiagnostic.warning(
          'android.resource_reference_cycle',
          'Resource reference cycle: ${cycle.description}. The resources '
              'in the cycle define each other, so none has a real value; '
              'icons or colours involving them may not resolve.',
          messageArgs: {'cycle': cycle.description},
          source: FieldSource.builtinParser,
        ));
      }
      if (cycles.truncated) {
        out.add(AnalysisDiagnostic.info(
          'android.resource_reference_cycle_truncated',
          'Only the first ${cycles.cycles.length} resource reference '
              'cycles are listed; there may be more in the table.',
          messageArgs: {'count': cycles.cycles.length},
          source: FieldSource.builtinParser,
        ));
      }
    }

    // 图标渲染过程中的说明。放在诊断里而不是只写日志：渲染失败会回退到
    // 「没有图标」，而回退必须能解释。
    for (final note in iconResolutionNotes) {
      out.add(AnalysisDiagnostic.warning(
        'android.icon_resolution',
        note,
        source: FieldSource.builtinParser,
      ));
    }

    return out;
  }

  (String, String) parseToKeyValue(String line, String separator) {
    final pos = line.indexOf(separator);
    if (pos != -1) {
      final key = line.substring(0, pos).trim();
      final value = line.substring(pos + 1).trim();
      return (key, value);
    }
    return (line.trim(), "");
  }

  (String, String) parseLineToKeyValue(String line) {
    return parseToKeyValue(line, ":");
  }

  (String, String) parseValueToKeyValue(String line) {
    return parseToKeyValue(line, "=");
  }

  String? parseString(String line) {
    final items = line.split(":");
    if (items.length == 2) {
      return items[1].trim();
    } else {
      others.add(line);
    }
    return null;
  }

  int? parseInt(String value) {
    return int.tryParse(value.trimSQ());
  }

  String parseValueForName(String text) {
    final (_, value) = parseValueToKeyValue(text);
    return value.trimSQ();
  }

  void parseLine(String line) {
    final (key, value) = parseLineToKeyValue(line);
    switch (key) {
      case "package":
        parsePackage(value);
        break;
      case "sdkVersion":
      case "minSdkVersion":
        sdkVersion = parseInt(value);
        break;
      case "targetSdkVersion":
        targetSdkVersion = parseInt(value);
        break;
      case "application-label":
        label = value.trimSQ();
        break;
      case "uses-permission":
        usesPermissions.add(parseValueForName(value));
        break;
      case "application":
        parseComponent(value, application);
        // 从application中获取主图标
        if (mainIconPath == null && application.icon != null) {
          mainIconPath = application.icon;
        }
        break;
      case "launchable-activity":
        final component = Component();
        parseComponent(value, component);
        launchableActivity.add(component);
        // 如果没有主图标且launchable-activity有图标，则使用它
        if (mainIconPath == null && component.icon != null) {
          mainIconPath = component.icon;
        }
        break;
      case "supports-screens":
        parseStringList(value, supportsScreens);
        break;
      case "locales":
        parseStringList(value, locales);
        break;
      case "densities":
        parseStringList(value, densities);
        break;
      case "supports-any-density":
        supportsAnyDensity = value.trimSQ() == "true";
        break;
      case "native-code":
        parseStringList(value, nativeCodes);
        break;
      default:
        {
          if (key.startsWith("application-label-")) {
            labels[key.substring("application-label-".length)] = value.trimSQ();
          } else if (key.startsWith("application-icon-")) {
            icons[key.substring("application-icon-".length)] = value.trimSQ();
          } else {
            others.add(line);
          }
          break;
        }
    }
  }

  void parsePackage(String text) {
    final items = text.split(" ");
    for (final item in items) {
      final (key, value) = parseValueToKeyValue(item);
      switch (key) {
        case "name":
          packageName = value.trimSQ();
          break;
        case "versionCode":
          versionCode = parseInt(value);
          break;
        case "versionName":
          versionName = value.trimSQ();
          break;
        case "platformBuildVersionName":
          platformBuildVersionName = value.trimSQ();
          break;
        case "platformBuildVersionCode":
          platformBuildVersionCode = parseInt(value);
          break;
        case "compileSdkVersion":
          compileSdkVersion = parseInt(value);
          break;
        case "compileSdkVersionCodename":
          compileSdkVersionCodename = value.trimSQ();
          break;
      }
    }
  }

  void parseComponent(String value, Component component) {
    final items = value.split(" ");
    for (final item in items) {
      final (key, value) = parseValueToKeyValue(item);
      switch (key) {
        case "name":
          component.name = value.trimSQ();
          break;
        case "label":
          component.label = value.trimSQ();
          break;
        case "icon":
          component.icon = value.trimSQ();
          break;
      }
    }
  }

  void parseStringList(String value, List<String> out) {
    final items = value.split(" ");
    for (final item in items) {
      out.add(item.trimSQ());
    }
  }

  // 从 application-icon-* 中按密度从大到小排列，返回 (dpi, path) 对
  List<MapEntry<int, String>> _buildIconCandidatesWithDpi() {
    final entries = <MapEntry<int, String>>[];
    icons.forEach((key, value) {
      final tmp = int.tryParse(key);
      if (tmp != null) {
        entries.add(MapEntry(tmp, value));
      }
      log.finer("_buildIconCandidates: key=$key, value=$value");
    });

    entries.sort((a, b) => b.key.compareTo(a.key));
    return entries;
  }

  /// 解析 `@res/0x7f100000` / `@0x7f100000` 这类资源 id 字符串。
  int? _parseResourceId(String value) {
    final match = RegExp(r'0x([0-9a-fA-F]{1,8})').firstMatch(value);
    if (match == null) return null;
    return int.tryParse(match.group(1)!, radix: 16);
  }

  /// 按文件头判断是否图片：混淆器会抹掉扩展名，唯一可靠的是 magic bytes。
  bool _looksLikeImageBytes(Uint8List data) => looksLikeImageBytes(data);

  bool _isBitmapIcon(String path) {
    return path.endsWith('.webp') || path.endsWith('.png');
  }

  bool _isBitmapPath(String path) {
    final lower = path.toLowerCase();
    return lower.endsWith('.webp') ||
        lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg');
  }

  bool _isXmlPath(String path) {
    return path.toLowerCase().endsWith('.xml');
  }

  Future<Image?> _decodeImageData(Uint8List data) async {
    // 病态图标的尺寸检查必须在交给引擎之前做：Skia 在超尺寸图片上崩溃时，
    // Dart 侧的 try/catch 接不到（Windows 上表现为整个进程消失）。
    if (!ImageGuard.isSafe(data)) return null;
    try {
      // 图标显示最大 96pt，512 物理像素足够；限制解码目标宽度可把
      // 峰值内存从"原图尺寸"降到"显示需要"。
      final codec = await instantiateImageCodec(data, targetWidth: 512);
      final frame = await codec.getNextFrame();
      codec.dispose();
      return frame.image;
    } catch (_) {
      return null;
    }
  }

  int _unknownPathScore(String candidate) {
    final lower = candidate.toLowerCase();
    var score = 0;
    if (lower.contains('mipmap')) score += 300;
    if (lower.contains('drawable')) score += 220;
    if (lower.contains('launcher')) score += 180;
    if (_isBitmapPath(lower)) score += 200;
    if (_isXmlPath(lower)) score += 120;
    if (lower.contains('-xxxhdpi')) score += 90;
    if (lower.contains('-xxhdpi')) score += 80;
    if (lower.contains('-xhdpi')) score += 70;
    if (lower.contains('-hdpi')) score += 60;
    if (lower.contains('-mdpi')) score += 50;
    return score;
  }

  List<String> _findUnknownCandidatePaths(
      List<String> allFiles, String candidate) {
    final raw = candidate.trim();
    if (raw.isEmpty) return const [];
    final normalized = raw.replaceAll('\\', '/');
    final files = allFiles;
    final result = <String>{};
    if (files.contains(normalized)) {
      result.add(normalized);
    }
    if (normalized.startsWith('/')) {
      final tmp = normalized.substring(1);
      if (files.contains(tmp)) {
        result.add(tmp);
      }
    }
    final base = path.basename(normalized).toLowerCase();
    for (final file in files) {
      final fileLower = file.toLowerCase();
      final fileBase = path.basename(fileLower);
      if (fileBase == base || fileLower.endsWith('/$base')) {
        result.add(file);
      }
    }
    final sorted = result.toList();
    sorted.sort((a, b) => _unknownPathScore(b).compareTo(_unknownPathScore(a)));
    return sorted;
  }

  /// 收集所有图标候选路径，构建 iconCandidates 列表（不渲染）
  Future<void> collectIconCandidates({
    ZipHelper? sharedZip,
    AdaptiveIconRenderer? sharedRenderer,
  }) async {
    iconCandidates.clear();

    if (mainIconPath == null || mainIconPath!.isEmpty) {
      if (icons.isEmpty) return;
    }

    final zip = sharedZip ?? ZipHelper();
    AdaptiveIconRenderer? adaptiveIconRenderer = sharedRenderer;
    try {
      if (sharedZip == null) await zip.open(apkPath);
      final aaptPath = CommandTools.findAapt2Path();
      final allFiles = zip.listFiles();
      // **存在性判断用 `Set`。** 候选路径有几十个，而条目列表动辄几千条 ——
      // `List.contains` 是逐个比对（O(条目数) × O(候选数)），大 APK 上这里是
      // 纯浪费。集合只建一次，之后每次判断都是 O(1)。
      final allFileSet = allFiles.toSet();

      // 构建 path -> knownDpi 的映射
      final dpiMap = <String, int>{};
      final candidatesWithDpi = _buildIconCandidatesWithDpi();
      for (final entry in candidatesWithDpi) {
        dpiMap[entry.value] = entry.key;
      }

      final candidates = <String>[];
      if (mainIconPath != null && mainIconPath!.isNotEmpty) {
        candidates.add(mainIconPath!);
        // 清单里写的是资源 id（`@res/0x7f100000`）时，真正的条目名只在
        // 资源表里。图标路径解析失败（混淆器改了名）就得在这里补一次，
        // 否则候选集只剩一个读不到的 id 字符串。
        final resId = _parseResourceId(mainIconPath!);
        final resolved = resId == null ? null : arscResources?[resId];
        if (resolved != null) {
          candidates.addAll(resolved.filePaths);
        }
      }
      candidates.addAll(candidatesWithDpi.map((e) => e.value));
      final uniqueCandidates = <String>[];
      final seenCandidates = <String>{};
      for (final item in candidates) {
        if (seenCandidates.add(item)) {
          uniqueCandidates.add(item);
        }
      }

      final prioritizedPaths = <String>[];
      final prioritizedSeen = <String>{};
      for (final iconPath in uniqueCandidates) {
        var resourceLinkedBitmaps = <String>[];
        if (_isXmlPath(iconPath) && aaptPath != null && aaptPath.isNotEmpty) {
          adaptiveIconRenderer ??= AdaptiveIconRenderer(
            apkPath: apkPath,
            aaptPath: aaptPath,
            zip: zip,
          );
          resourceLinkedBitmaps = await adaptiveIconRenderer
              .findBitmapAlternativesForPath(iconPath);
        }
        if (prioritizedSeen.add(iconPath)) {
          prioritizedPaths.add(iconPath);
        }
        for (final bitmap in resourceLinkedBitmaps) {
          if (prioritizedSeen.add(bitmap)) {
            prioritizedPaths.add(bitmap);
          }
        }
      }

      // 收集有效候选
      final validPaths = <String>[];
      for (final iconPath in prioritizedPaths) {
        if (_isBitmapIcon(iconPath)) {
          if (allFileSet.contains(iconPath)) {
            validPaths.add(iconPath);
          }
        } else if (_isXmlPath(iconPath)) {
          if (allFileSet.contains(iconPath)) {
            validPaths.add(iconPath);
          }
        } else if (allFileSet.contains(iconPath)) {
          // 混淆后的资源条目没有扩展名（`.../7`），但是不是图片要看字节。
          // 能打开到就先进候选，渲染阶段再按 magic 判断。
          validPaths.add(iconPath);
        } else {
          // 资源引用或未知路径，尝试解析
          final resolvedPaths = _findUnknownCandidatePaths(allFiles, iconPath);
          if (resolvedPaths.isNotEmpty) {
            for (final resolved in resolvedPaths) {
              if (prioritizedSeen.add(resolved)) {
                validPaths.add(resolved);
              }
            }
          } else {
            // 保留原始路径（可能是资源引用，渲染时由 AdaptiveIconRenderer 处理）
            validPaths.add(iconPath);
          }
        }
      }

      // 兜底：启发式扫描
      if (validPaths.isEmpty) {
        final fallbackCandidates = allFiles
            .where((e) {
              final lower = e.toLowerCase();
              return lower.contains('mipmap') ||
                  (lower.contains('drawable') && lower.contains('launcher'));
            })
            .toSet()
            .toList()
          ..sort(
              (a, b) => _unknownPathScore(b).compareTo(_unknownPathScore(a)));
        for (final candidate in fallbackCandidates) {
          if (prioritizedSeen.add(candidate)) {
            validPaths.add(candidate);
          }
        }
      }

      // 去除 _round 后缀的变体
      final filtered = validPaths.where((p) {
        final lower = p.toLowerCase();
        return !lower.contains('_round.');
      }).toList();

      // 构建 IconCandidate 对象，传入已知 DPI
      final seen = <String>{};
      for (final p in filtered) {
        if (seen.add(p)) {
          iconCandidates.add(IconCandidate.fromPath(p, knownDpi: dpiMap[p]));
        }
      }

      log.fine(
          'collectIconCandidates: found ${iconCandidates.length} candidates: ${iconCandidates.map((c) => c.path).join(", ")}');
    } catch (e) {
      log.warning('collectIconCandidates: 收集图标候选失败: $e');
    } finally {
      // 只清理自己创建的资源，共享资源由调用者管理
      if (sharedRenderer == null) adaptiveIconRenderer?.dispose();
      if (sharedZip == null) zip.close();
    }
  }

  /// 渲染指定索引的候选图标，结果缓存到 IconCandidate.renderedImage
  Future<Image?> renderIcon(
    int index, {
    ZipHelper? sharedZip,
    AdaptiveIconRenderer? sharedRenderer,
  }) async {
    if (index < 0 || index >= iconCandidates.length) return null;
    final candidate = iconCandidates[index];

    // 已有缓存，直接返回
    if (candidate.renderedImage != null) return candidate.renderedImage;

    final zip = sharedZip ?? ZipHelper();
    AdaptiveIconRenderer? adaptiveIconRenderer = sharedRenderer;
    try {
      if (sharedZip == null) await zip.open(apkPath);
      final aaptPath = CommandTools.findAapt2Path();
      final iconPath = candidate.path;

      if (_isBitmapIcon(iconPath) || _isBitmapPath(iconPath)) {
        final data = await _readIconBytes(zip, iconPath);
        if (data != null) {
          final image = await _decodeImageData(data);
          if (image != null) {
            candidate.renderedImage = image;
            log.fine('renderIcon: 渲染位图图标: $iconPath');
            return image;
          }
        }
      }

      if (_isXmlPath(iconPath)) {
        // 渲染器**不依赖 aapt2**：`loadIcon` 已经把内置解析器的资源表给了
        // `sharedRenderer`（见那里的注释「当有 arsc 数据时，即使没有 aapt2
        // 也能创建渲染器」）。
        //
        // 这里原先只判断 `aaptPath` 非空，于是那条能力被这道门挡死了 ——
        // 没装 aapt2 的机器上 XML 图标一律画不出来，**而且不留任何说明**。
        // 现在只要调用方备好了资源表（`sharedRenderer != null`）就放行。
        final aaptAvailable = aaptPath != null && aaptPath.isNotEmpty;
        if (aaptAvailable || sharedRenderer != null) {
          adaptiveIconRenderer ??= AdaptiveIconRenderer(
            apkPath: apkPath,
            aaptPath: aaptPath ?? '',
            zip: zip,
          );
          final image = await adaptiveIconRenderer.render(iconPath);
          if (image != null) {
            candidate.renderedImage = image;
            log.fine('renderIcon: 渲染XML图标: $iconPath');
            return image;
          }
        }
      }

      // 扩展名被抹掉的图片：按 magic bytes 判断，PNG/JPEG/WebP/GIF 直接解码。
      // 放在 XML/资源引用分支之前，避免把 `.../7` 这种名字交给渲染器。
      if (!_isXmlPath(iconPath)) {
        final data = await zip.readFileContent(iconPath);
        if (data != null && _looksLikeImageBytes(data)) {
          final image = await _decodeImageData(data);
          if (image != null) {
            candidate.renderedImage = image;
            log.fine('renderIcon: 按 magic bytes 渲染图标: \$iconPath');
            return image;
          }
        }
      }

      // 尝试作为资源引用渲染
      if (aaptPath != null && aaptPath.isNotEmpty) {
        adaptiveIconRenderer ??= AdaptiveIconRenderer(
          apkPath: apkPath,
          aaptPath: aaptPath,
          zip: zip,
        );
        final rendered = await adaptiveIconRenderer.render(iconPath);
        if (rendered != null) {
          candidate.renderedImage = rendered;
          log.fine('renderIcon: 渲染资源引用图标: $iconPath');
          return rendered;
        }
      }

      log.fine('renderIcon: 无法渲染图标: $iconPath');
    } catch (e) {
      log.warning('renderIcon: 渲染图标失败: $e');
    } finally {
      if (sharedRenderer == null) adaptiveIconRenderer?.dispose();
      if (sharedZip == null) zip.close();
    }
    return null;
  }

  /// 读取图标条目字节，并在读取结果不像图片时按本地文件头重读。
  ///
  /// 加固包会让中央目录与实际数据对不上：`archive` 按中央目录读出来的
  /// 是几十字节的碎片（实测 33 B），但同一路径的本地条目其实是完整的
  /// 39 KB PNG。判断依据只能是 magic bytes —— 不解码、只看头。
  Future<Uint8List?> _readIconBytes(ZipHelper zip, String iconPath) async {
    final data = await zip.readFileContent(iconPath);
    if (data != null && looksLikeImageBytes(data)) return data;
    final local = readLocalEntryPrefix(
      apkPath,
      iconPath,
      maxBytes: 16 * 1024 * 1024,
    );
    if (local != null && looksLikeImageBytes(local)) {
      log.fine('renderIcon: 按本地文件头重读图标 $iconPath');
      return local;
    }
    return data;
  }

  /// 加载APK图标（兼容接口）
  /// 先收集候选，再渲染第一个可用的
  /// 共享 ZipHelper 和 AdaptiveIconRenderer，避免资源表重复加载
  Future<Image?> loadIcon() async {
    final zip = ZipHelper();
    AdaptiveIconRenderer? sharedRenderer;
    try {
      await zip.open(apkPath);
      final aaptPath = CommandTools.findAapt2Path() ?? '';

      // 当有 arsc 数据时，即使没有 aapt2 也能创建渲染器（不需要 aapt2 dump resources）
      if (aaptPath.isNotEmpty || arscResources != null) {
        sharedRenderer = AdaptiveIconRenderer(
          apkPath: apkPath,
          aaptPath: aaptPath,
          zip: zip,
        );
        // 从 builtin 解析器的 arsc 数据预加载资源表，完全替代 aapt2
        if (arscResources != null) {
          sharedRenderer.preloadResourceTableFromArsc(arscResources!);
        }
      }

      await collectIconCandidates(
        sharedZip: zip,
        sharedRenderer: sharedRenderer,
      );
      if (iconCandidates.isEmpty) {
        log.fine('loadIcon: 未找到可用图标');
        return null;
      }

      // 按顺序尝试渲染，直到成功
      for (var i = 0; i < iconCandidates.length; i++) {
        final image = await renderIcon(
          i,
          sharedZip: zip,
          sharedRenderer: sharedRenderer,
        );
        if (image != null) {
          return image;
        }
      }

      log.fine('loadIcon: 所有候选图标渲染失败');
      return null;
    } finally {
      final renderer = sharedRenderer;
      if (renderer != null) {
        // 图标渲染失败会回退到「没有图标」，而**回退必须能解释** ——
        // 把渲染器记下的说明（引用成环、深度触顶）带到 ApkInfo 上，
        // 最终进「解析诊断」卡片。此前这些情况只写进日志，界面上是空白。
        iconResolutionNotes = List.of(renderer.resolutionNotes);
        renderer.dispose();
      }
      zip.close();
    }
  }

  /// 为导出渲染高清图标（XML 矢量图使用更大 canvas + 透明背景）
  /// 位图图标直接解码原始分辨率
  Future<Image?> renderIconForExport(int index, {int exportSize = 1024}) async {
    if (index < 0 || index >= iconCandidates.length) return null;
    final candidate = iconCandidates[index];
    final iconPath = candidate.path;

    final zip = ZipHelper();
    AdaptiveIconRenderer? adaptiveIconRenderer;
    try {
      await zip.open(apkPath);
      final aaptPath = CommandTools.findAapt2Path();

      // 位图：直接解码原始分辨率
      if (_isBitmapIcon(iconPath) || _isBitmapPath(iconPath)) {
        final data = await _readIconBytes(zip, iconPath);
        if (data != null) {
          return await _decodeImageData(data);
        }
      }

      // XML 矢量图：高分辨率 + 透明背景
      if (aaptPath != null && aaptPath.isNotEmpty) {
        adaptiveIconRenderer = AdaptiveIconRenderer(
          apkPath: apkPath,
          aaptPath: aaptPath,
          zip: zip,
        );
        return await adaptiveIconRenderer.render(
          iconPath,
          canvasSize: exportSize,
          transparentBackground: true,
        );
      }
    } catch (e) {
      log.warning('renderIconForExport: 导出渲染失败: $e');
    } finally {
      adaptiveIconRenderer?.dispose();
      zip.close();
    }
    return null;
  }

  /// 将指定索引的 XML 矢量图标候选导出为 SVG 字符串。
  /// 支持解析 adaptive-icon 中引用的 vector drawable。
  Future<String?> exportSvgString(int index) async {
    if (index < 0 || index >= iconCandidates.length) return null;
    final candidate = iconCandidates[index];
    if (candidate.type != IconCandidateType.xmlVector) return null;

    final zip = ZipHelper();
    AdaptiveIconRenderer? renderer;
    try {
      await zip.open(apkPath);
      final aaptPath = CommandTools.findAapt2Path();
      if (aaptPath == null || aaptPath.isEmpty) {
        // 无 aapt 时直接读取 XML 字节尝试转换
        final bytes = await zip.readFileContent(candidate.path);
        if (bytes != null) {
          return VectorToSvg.convert(bytes);
        }
        return null;
      }

      renderer = AdaptiveIconRenderer(
        apkPath: apkPath,
        aaptPath: aaptPath,
        zip: zip,
      );

      // 优先尝试 adaptive-icon 完整导出（包含 background + foreground）
      final adaptiveData =
          await renderer.resolveAdaptiveIconForSvg(candidate.path);
      if (adaptiveData != null) {
        if (adaptiveData.backgroundVector != null) {
          await renderer.resolveVectorColorRefs(adaptiveData.backgroundVector!);
          await renderer
              .resolveVectorGradientRefs(adaptiveData.backgroundVector!);
        }
        if (adaptiveData.foregroundVector != null) {
          await renderer.resolveVectorColorRefs(adaptiveData.foregroundVector!);
          await renderer
              .resolveVectorGradientRefs(adaptiveData.foregroundVector!);
        }
        return VectorToSvg.convertAdaptiveIconData(adaptiveData);
      }

      // 回退：单个 vector drawable 导出
      final vectorElement =
          await renderer.resolveToVectorElement(candidate.path);
      if (vectorElement != null) {
        await renderer.resolveVectorColorRefs(vectorElement);
        await renderer.resolveVectorGradientRefs(vectorElement);
        return VectorToSvg.convertElement(vectorElement);
      }
      return null;
    } catch (e) {
      log.warning('exportSvgString: SVG 导出失败: $e');
      return null;
    } finally {
      renderer?.dispose();
      zip.close();
    }
  }

  @override
  String toString() {
    return 'ApkInfo{apkPath: $apkPath, apkSize: $apkSize, isXapk: $isXapk, archiveType: $archiveType, packageName: $packageName, versionCode: $versionCode, versionName: $versionName, platformBuildVersionName: $platformBuildVersionName, platformBuildVersionCode: $platformBuildVersionCode, compileSdkVersion: $compileSdkVersion, compileSdkVersionCodename: $compileSdkVersionCodename, sdkVersion: $sdkVersion, targetSdkVersion: $targetSdkVersion, label: $label, mainIcon: $mainIconPath, labels: $labels, usesPermissions: $usesPermissions, icons: $icons, application: $application, launchableActivity: $launchableActivity, userFeatures: $userFeatures, userFeaturesNotRequired: $userFeaturesNotRequired, userImpliedFeatures: $userImpliedFeatures, supportsScreens: $supportsScreens, locales: $locales, densities: $densities, supportsAnyDensity: $supportsAnyDensity, nativeCodes: $nativeCodes, others: $others, xapkName: $xapkName, splitConfigs: $splitConfigs, splitApks: $splitApks, archiveApks: $archiveApks, obbFiles: $obbFiles, totalSize: $totalSize}';
  }

  /// 释放持有的 GPU 资源（dart:ui.Image）
  void dispose() {
    for (final candidate in iconCandidates) {
      candidate.dispose();
    }
    iconCandidates.clear();
    // mainIconImage 指向某个候选的 renderedImage，已在上面释放
    mainIconImage = null;
  }

  void reset() {
    apkPath = "";
    apkSize = 0;
    isXapk = false;
    archiveType = null;
    packageName = null;
    versionCode = null;
    versionName = null;
    platformBuildVersionName = null;
    platformBuildVersionCode = null;
    compileSdkVersion = null;
    compileSdkVersionCodename = null;
    sdkVersion = null;
    targetSdkVersion = null;
    maxSdkVersion = null;
    applicationDebuggable = null;
    components.clear();
    manifestSource = FieldSource.unknown;
    hardeningObservations = [];
    structure = const apk_parser.ContainerStructure();
    label = null;
    mainIconPath = null;
    for (final candidate in iconCandidates) {
      candidate.dispose();
    }
    iconCandidates.clear();
    mainIconImage = null;
    labels.clear();
    usesPermissions.clear();
    icons.clear();
    application = Component();
    launchableActivity.clear();
    userFeatures.clear();
    userFeaturesNotRequired.clear();
    userImpliedFeatures.clear();
    supportsScreens.clear();
    locales.clear();
    densities.clear();
    supportsAnyDensity = null;
    nativeCodes.clear();
    others.clear();
    md5Hash = null;
    sha1Hash = null;
    xapkName = null;
    splitConfigs.clear();
    splitApks.clear();
    archiveApks.clear();
    obbFiles.clear();
    totalSize = null;
    originalText = "";
    securityResult = null;
    // 失败原因不清空的话，换一个能解析的文件后旧的「读不出来」仍会显示。
    parseFailureReason = null;
    aabResourceFailure = null;
  }
}

class Component {
  String? name;
  String? label;
  String? icon;

  Component({this.name, this.label, this.icon});

  @override
  String toString() {
    return 'Component{name: $name, label: $label, icon: $icon}';
  }
}
