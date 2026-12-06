import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

/// 运行阶段轨迹。
///
/// 为什么需要它：Windows 上出现过「解析完成后进程直接消失」，Dart 层没有任何
/// 异常（`PlatformDispatcher.onError` 也没收到），说明崩溃发生在引擎/原生层，
/// 日志框架根本来不及写。这里用**同步追加**的方式，每进入一个阶段就先落盘一行，
/// 这样即使进程被系统杀掉，文件里也能看到最后到达的阶段。
///
/// 三条约束：
/// - 同步写、立即 flush：崩溃不可预期，异步缓冲等于没写；
/// - 只记阶段名与文件名，不记包内容 —— 轨迹文件可能被用户发给别人；
/// - 文件有上限：保留最近 300 行，避免长年累月占空间。
class RunTrace {
  RunTrace._();

  static const String _fileName = 'run-trace.log';
  static const int _maxLines = 300;

  static File? _file;
  static String? _sessionId;
  static bool _enabled = false;

  /// 「上次运行没走到干净退出」的标记文件。
  ///
  /// 为什么放在 `%TEMP%`：原生层的 `wWinMain` 要在引擎启动前读到它，才能
  /// 决定是否退回软件渲染；Dart 的 application support 目录路径由
  /// path_provider 计算，原生侧算不出来。启动时写入、干净退出时删除，
  /// 崩溃时文件就留下来了。
  static File? _inflightMarker;

  static File? _markerFile() {
    if (!Platform.isWindows) return null;
    final temp = Platform.environment['TEMP'] ?? Platform.environment['TMP'];
    if (temp == null || temp.isEmpty) return null;
    return File(path.join(temp, 'AppInfoTool-inflight.flag'));
  }

  /// 初始化。失败时静默禁用 —— 追踪本身不能影响应用启动。
  static Future<void> init() async {
    try {
      final support = await getApplicationSupportDirectory();
      await initAt(support);
    } catch (error) {
      debugPrint('RunTrace: 初始化失败，本次不记录轨迹: $error');
      _enabled = false;
    }
  }

  /// 注入目录版本，供测试使用。
  @visibleForTesting
  static Future<void> initAt(Directory support) async {
    try {
      final dir = Directory(path.join(support.path, 'logs'));
      if (!dir.existsSync()) dir.createSync(recursive: true);
      _file = File(path.join(dir.path, _fileName));
      _sessionId = DateTime.now().toUtc().toIso8601String();
      _enabled = true;
      _inflightMarker = _markerFile();
      try {
        _inflightMarker?.writeAsStringSync(
          DateTime.now().toUtc().toIso8601String(),
          flush: true,
        );
      } catch (_) {
        // 标记写不进去只影响自动降级，不影响轨迹本身。
      }
      await _trim();
      mark('session.start');
    } catch (error) {
      debugPrint('RunTrace: 初始化失败，本次不记录轨迹: $error');
      _enabled = false;
    }
  }

  /// 原生层轨迹（`%TEMP%\AppInfoTool-native.log`）的最后几行。
  ///
  /// 为什么由 Dart 读：崩溃发生在引擎里时，用户找不到 `%TEMP%` 下的文件，
  /// 而崩溃提示弹窗是唯一还会被看到的界面。把两端轨迹放在一起，用户截一张
  /// 图就够，不需要敲命令。
  static Future<List<String>> nativeTraceTail({int maxLines = 24}) async {
    if (!Platform.isWindows) return const [];
    final temp = Platform.environment['TEMP'] ?? Platform.environment['TMP'];
    if (temp == null || temp.isEmpty) return const [];
    try {
      final file = File(path.join(temp, 'AppInfoTool-native.log'));
      if (!file.existsSync()) return const [];
      final lines = file.readAsLinesSync();
      if (lines.length <= maxLines) return lines;
      return lines.sublist(lines.length - maxLines);
    } catch (_) {
      return const [];
    }
  }

  /// 轨迹文件路径，供「打开日志目录」与崩溃提示使用。
  static String? get filePath => _file?.path;

  /// 记录一个阶段。同步写，且吞掉所有异常。
  /// 每个进程只记一次。用于 build 这类每帧都会执行、又必须在崩溃前
  /// 留下证据的位置；重复写会把 300 行环形缓冲冲掉真正的断点。
  static void markOnce(String stage) {
    if (_once.add(stage)) mark(stage);
  }

  static final Set<String> _once = <String>{};

  static void resetOnceForTest() => _once.clear();

  static void mark(String stage) {
    if (!_enabled) return;
    final file = _file;
    final session = _sessionId;
    if (file == null || session == null) return;
    try {
      final line = '${DateTime.now().toUtc().toIso8601String()} '
          '[${_sessionIdShort(session)}] $stage\n';
      file.writeAsStringSync(line, mode: FileMode.append, flush: true);
    } catch (_) {
      // 写不进去就放弃：崩溃诊断不能反过来成为新的崩溃源。
    }
  }

  /// 正常退出标记。只有看到它，下次启动才认为上次是干净退出。
  static void markCleanExit() {
    mark('session.clean');
    try {
      _inflightMarker?.deleteSync();
    } catch (_) {
      // 文件可能已被清理；删除失败不影响退出。
    }
  }

  /// 上次会话未正常退出时，返回最后几个阶段；干净退出返回 null。
  ///
  /// 只读最后 [tailLines] 行：整个文件可能有上千行历史会话，没必要全读。
  static Future<String?> lastUncleanReport({int tailLines = 12}) async {
    final file = _file;
    if (file == null || !file.existsSync()) return null;
    try {
      final lines = file.readAsLinesSync();
      if (lines.isEmpty) return null;
      final tail = lines.length <= tailLines
          ? lines
          : lines.sublist(lines.length - tailLines);
      // 找最后一行的 session id，再用它判断这一段有没有 clean。
      final last = tail.last;
      final id = RegExp(r'\[([0-9a-f]{6})\]').firstMatch(last)?.group(1);
      if (id == null) return null;
      final sessionLines =
          lines.where((line) => line.contains('[$id]')).toList(growable: false);
      if (sessionLines.isEmpty) return null;
      if (sessionLines.last.endsWith('session.clean')) return null;
      return sessionLines.join('\n');
    } catch (error) {
      debugPrint('RunTrace: 读取上次轨迹失败: $error');
      return null;
    }
  }

  /// 清空轨迹（设置里的「清理」用不到它，但测试需要）。
  @visibleForTesting
  static void resetForTest() {
    _file = null;
    _sessionId = null;
    _enabled = false;
  }

  static String _sessionIdShort(String session) {
    // 用时间戳后 6 位十六进制当短 id，够区分前后两次会话。
    final hash = session.hashCode & 0xffffff;
    return hash.toRadixString(16).padLeft(6, '0');
  }

  static Future<void> _trim() async {
    final file = _file;
    if (file == null || !file.existsSync()) return;
    try {
      final lines = file.readAsLinesSync();
      if (lines.length <= _maxLines) return;
      file.writeAsStringSync(
        '${lines.sublist(lines.length - _maxLines).join('\n')}\n',
      );
    } catch (_) {
      // 裁剪失败不影响追加。
    }
  }
}
