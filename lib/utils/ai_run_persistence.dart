import 'dart:io';
import 'dart:math';

import 'package:ai_analysis/ai_analysis.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'package:apk_info_tool/models/ai/ai_run_record.dart';
import 'package:apk_info_tool/utils/ai_run_store.dart';
import 'package:apk_info_tool/utils/logger.dart';

/// 把一次成功的 AI 研判写进本地历史。
///
/// 失败只记日志、不打扰用户：报告已经显示在屏幕上，存档是附加价值，
/// 不能因为磁盘问题把结论盖掉。返回记录（用于设置页刷新计数），失败为 null。
Future<AiRunRecord?> persistAiRun({
  required AiAnalysisResult result,
  required String title,
  required String mode,
  required String language,
  String? packagePath,
  AiRunStore? store,
}) async {
  try {
    final target = store ?? AiRunStore(await getApplicationSupportDirectory());
    final now = DateTime.now().toUtc();
    // id 里带时间戳，保证排序稳定；随机后缀避免同一秒两次运行撞名。
    final suffix = Random().nextInt(0xFFFF).toRadixString(16).padLeft(4, '0');
    final id = 'ai_${now.millisecondsSinceEpoch}_$suffix';
    final markdown = AiReportText.markdown(result, language: language);
    final record = AiRunRecord.fromReport(
      id: id,
      createdAt: now,
      mode: mode,
      title: title,
      markdown: markdown,
      resultJson: result.toJsonWithExecution(),
      packagePath: packagePath,
    );
    await target.save(record);
    return record;
  } catch (error) {
    log.warning('persistAiRun failed: $error');
    return null;
  }
}

/// 历史仓库（固定放在应用数据目录）。
Future<AiRunStore> openAiRunStore() async {
  final support = await getApplicationSupportDirectory();
  return AiRunStore(support);
}

/// 历史里每条记录的展示用时间：本地时区、精确到分钟。
String formatAiRunTime(DateTime utc) {
  final local = utc.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}

/// 仅测试用：注入内存目录。
@visibleForTesting
Future<AiRunRecord?> persistAiRunTo(
  AiRunStore store, {
  required AiAnalysisResult result,
  required String title,
  required String mode,
  required String language,
}) {
  return persistAiRun(
    result: result,
    title: title,
    mode: mode,
    language: language,
    store: store,
  );
}

/// 目录路径（用于调试日志）。
String describeAiRunDir(Directory dir) => dir.path;
