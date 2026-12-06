import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/models/ai/ai_run_record.dart';
import 'package:apk_info_tool/utils/ai_run_persistence.dart';
import 'package:apk_info_tool/utils/ai_run_store.dart';

/// 打开 AI 研判历史。
///
/// 列表只读索引（不解析报告正文）；点开某条才读单条文件。这样即使历史
/// 攒了 50 条，打开对话框也不会一次反序列化几十份报告。
Future<void> showAiHistoryDialog(BuildContext context) async {
  final store = await openAiRunStore();
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (_) => AiHistoryDialog(store: store),
  );
}

class AiHistoryDialog extends StatefulWidget {
  const AiHistoryDialog({super.key, required this.store});

  final AiRunStore store;

  @override
  State<AiHistoryDialog> createState() => _AiHistoryDialogState();
}

class _AiHistoryDialogState extends State<AiHistoryDialog> {
  List<AiRunSummary>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await widget.store.listSummaries();
      if (!mounted) return;
      setState(() => _items = items);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
    }
  }

  Future<void> _delete(AiRunSummary item) async {
    await widget.store.delete(item.id);
    if (!mounted) return;
    setState(() => _items = _items?.where((e) => e.id != item.id).toList());
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(t.ai_history.deleted)));
  }

  Future<void> _open(AiRunSummary item) async {
    final record = await widget.store.load(item.id);
    if (!mounted) return;
    if (record == null) return;
    await showDialog<void>(
      context: context,
      builder: (_) => _AiRunView(record: record),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = _items;
    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.history, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child:
                Text(t.ai_history.title, style: const TextStyle(fontSize: 15)),
          ),
          IconButton(
            tooltip: t.base.close,
            icon: const Icon(Icons.close, size: 18),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      content: SizedBox(
        width: 640,
        height: 420,
        child: _error != null
            ? Text('$_error', style: TextStyle(color: theme.colorScheme.error))
            : items == null
                ? const Center(child: CircularProgressIndicator())
                : items.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.inbox_outlined,
                                size: 32,
                                color: theme.colorScheme.onSurfaceVariant),
                            const SizedBox(height: 8),
                            Text(t.ai_history.empty,
                                style: theme.textTheme.bodyMedium),
                            const SizedBox(height: 4),
                            Text(
                              t.ai_history.empty_hint,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      )
                    : AiHistoryList(
                        items: items,
                        onView: _open,
                        onDelete: _delete,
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

class _SeveritySummary extends StatelessWidget {
  const _SeveritySummary({required this.counts});

  final Map<String, int> counts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final parts = <String>[
      if ((counts['critical'] ?? 0) > 0) 'C${counts['critical']}',
      if ((counts['high'] ?? 0) > 0) 'H${counts['high']}',
      if ((counts['medium'] ?? 0) > 0) 'M${counts['medium']}',
      if ((counts['low'] ?? 0) > 0) 'L${counts['low']}',
    ];
    if (parts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Text(
        parts.join(' '),
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _AiRunView extends StatelessWidget {
  const _AiRunView({required this.record});

  final AiRunRecord record;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Row(
        children: [
          Expanded(
            child: Text(record.title,
                style: const TextStyle(fontSize: 15),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
          ),
          IconButton(
            tooltip: t.ai_history.copy,
            icon: const Icon(Icons.copy_all_outlined, size: 18),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: record.markdown));
              if (context.mounted) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text(t.ai_history.copied)));
              }
            },
          ),
          IconButton(
            tooltip: t.base.close,
            icon: const Icon(Icons.close, size: 18),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      content: SizedBox(
        width: 720,
        height: 480,
        child: SingleChildScrollView(
          child: SelectableText(
            record.markdown,
            style: theme.textTheme.bodySmall?.copyWith(
              fontFamily: 'monospace',
              height: 1.5,
            ),
          ),
        ),
      ),
    );
  }
}

/// 历史列表本身（不负责 IO）。
///
/// 从对话框里拆出来是为了能在 widget 测试里直接泵：对话框的 initState
/// 会读磁盘，而 `testWidgets` 默认的 fake-async 区里真实文件 IO 会挂住
/// （项目里已经踩过三次）。列表只吃数据，测试就不需要磁盘。
class AiHistoryList extends StatelessWidget {
  const AiHistoryList({
    super.key,
    required this.items,
    required this.onView,
    required this.onDelete,
  });

  final List<AiRunSummary> items;
  final void Function(AiRunSummary) onView;
  final void Function(AiRunSummary) onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView.separated(
      itemCount: items.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final item = items[index];
        return ListTile(
          dense: true,
          title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            '${formatAiRunTime(item.createdAt)} · '
            '${item.provider}/${item.model} · '
            '${t.ai_history.evidence_count(count: item.evidenceCount)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          leading: Text(
            item.mode == 'diff'
                ? t.ai_history.mode_diff
                : t.ai_history.mode_single,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _SeveritySummary(counts: item.severityCounts),
              IconButton(
                tooltip: t.ai_history.view,
                icon: const Icon(Icons.visibility_outlined, size: 18),
                onPressed: () => onView(item),
              ),
              IconButton(
                tooltip: t.ai_history.delete,
                icon: const Icon(Icons.delete_outline, size: 18),
                onPressed: () => onDelete(item),
              ),
            ],
          ),
        );
      },
    );
  }
}
