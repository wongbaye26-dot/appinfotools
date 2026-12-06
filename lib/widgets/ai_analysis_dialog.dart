import 'dart:io';

import 'package:ai_analysis/ai_analysis.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../gen/strings.g.dart';
import 'ai_report_view.dart';

/// 打开 AI 研判对话框并等待一次运行。
///
/// 传 [run] 而不是文件路径：对话框不负责取证，调用方（分析页 / 对比页）才知道
/// 该拿哪些结果。这样单包与对比两个入口可以共用同一份进度/错误/结果 UI。
Future<void> showAiAnalysisDialog(
  BuildContext context, {
  required String title,
  required bool configured,
  required Future<AiAnalysisResult> Function() run,
  ValueChanged<AiAnalysisResult>? onResult,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _AiAnalysisDialog(
      title: title,
      configured: configured,
      run: run,
      onResult: onResult,
    ),
  );
}

class _AiAnalysisDialog extends StatefulWidget {
  const _AiAnalysisDialog({
    required this.title,
    required this.configured,
    required this.run,
    this.onResult,
  });

  final String title;
  final bool configured;
  final Future<AiAnalysisResult> Function() run;

  /// 成功拿到结果时回调一次：调用方在这里落盘历史，对话框不关心存储。
  final ValueChanged<AiAnalysisResult>? onResult;

  @override
  State<_AiAnalysisDialog> createState() => _AiAnalysisDialogState();
}

class _AiAnalysisDialogState extends State<_AiAnalysisDialog> {
  Future<AiAnalysisResult>? _future;
  bool _reported = false;

  void _report(AiAnalysisResult result) {
    if (_reported) return;
    _reported = true;
    widget.onResult?.call(result);
  }

  @override
  void initState() {
    super.initState();
    if (widget.configured) {
      _future = widget.run();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.auto_awesome_outlined,
              size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
              child: Text(widget.title, style: const TextStyle(fontSize: 15))),
          IconButton(
            tooltip: t.base.close,
            icon: const Icon(Icons.close, size: 18),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      content: SizedBox(
        width: 620,
        child: !widget.configured
            ? _NotConfigured()
            : FutureBuilder<AiAnalysisResult>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            t.ai.analyzing,
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    );
                  }
                  if (snapshot.hasError) {
                    return _ErrorView(error: snapshot.error!);
                  }
                  final result = snapshot.data;
                  if (result == null) {
                    return _ErrorView(error: t.ai.failed);
                  }
                  // 只在成功渲染时回调一次；放在 build 里而不用 initState，
                  // 因为 Future 完成前拿不到结果。
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _report(result);
                  });
                  return SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _ExportBar(result: result),
                        AiReportView(result: result),
                      ],
                    ),
                  );
                },
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t.base.close),
        ),
      ],
    );
  }
}

class _NotConfigured extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.key_off_outlined, size: 24, color: theme.hintColor),
          const SizedBox(height: 10),
          Text(
            t.ai.not_configured,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(fontSize: 12.5),
          ),
          const SizedBox(height: 6),
          Text(
            t.ai.not_configured_hint,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall
                ?.copyWith(fontSize: 11, height: 1.5, color: theme.hintColor),
          ),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final detail = switch (error) {
      AiAnalysisException(:final code, :final message, :final problems) =>
        problems.isEmpty
            ? '$code: $message'
            : '$code: $message\n${problems.join('\n')}',
      _ => error.toString(),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(Icons.error_outline, size: 16, color: theme.colorScheme.error),
            const SizedBox(width: 6),
            Text(
              t.ai.failed,
              style: theme.textTheme.labelLarge
                  ?.copyWith(color: theme.colorScheme.error),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SelectableText(
          detail,
          style: theme.textTheme.bodySmall?.copyWith(
            fontFamily: 'monospace',
            fontFamilyFallback: const ['Menlo', 'Courier'],
            fontSize: 10.5,
            height: 1.5,
          ),
        ),
      ],
    );
  }
}

/// 导出栏：把这次研判存下来。
///
/// 只提供「复制 JSON」与「导出 Markdown」：两者都是结果原文，不经过界面翻译，
/// 换了语言版本也不会让存档内容发生变化。
class _ExportBar extends StatelessWidget {
  const _ExportBar({required this.result});

  final AiAnalysisResult result;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return Wrap(
      spacing: 4,
      children: [
        TextButton.icon(
          onPressed: () async {
            await Clipboard.setData(
              ClipboardData(text: AiReportText.json(result)),
            );
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(t.ai.copied)),
            );
          },
          icon: const Icon(Icons.copy_all_outlined, size: 15),
          label: Text(t.ai.copy_json),
        ),
        TextButton.icon(
          onPressed: () async {
            final path = await FilePicker.platform.saveFile(
              dialogTitle: t.ai.export_markdown,
              fileName: 'ai-analysis.md',
              type: FileType.custom,
              allowedExtensions: const ['md'],
            );
            if (path == null) return;
            await File(path).writeAsString(
              AiReportText.markdown(
                result,
                language: LocaleSettings.currentLocale.languageCode == 'zh'
                    ? 'zh-Hans'
                    : 'en',
              ),
            );
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(t.ai.exported(path: path))),
            );
          },
          icon: const Icon(Icons.save_alt_outlined, size: 15),
          label: Text(t.ai.export_markdown),
        ),
        TextButton.icon(
          onPressed: () async {
            final path = await FilePicker.platform.saveFile(
              dialogTitle: t.ai.export_html,
              fileName: 'ai-analysis.html',
              type: FileType.custom,
              allowedExtensions: const ['html'],
            );
            if (path == null) return;
            await File(path).writeAsString(
              AiReportHtml.render(
                result,
                language: LocaleSettings.currentLocale.languageCode == 'zh'
                    ? 'zh-Hans'
                    : 'en',
              ),
            );
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(t.ai.exported(path: path))),
            );
          },
          icon: const Icon(Icons.html_outlined, size: 15),
          label: Text(t.ai.export_html),
        ),
      ],
    );
  }
}
