import 'dart:io';

import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/providers/info_page_provider.dart';
import 'package:apk_info_tool/theme/v4_theme.dart';
import 'package:apk_info_tool/ui/shell/page_header.dart';
import 'package:apk_info_tool/ui/shell/shell_navigation.dart';
import 'package:apk_info_tool/utils/batch_analysis.dart';
import 'package:apk_info_tool/utils/package_file_type.dart';
import 'package:apk_info_tool/utils/report_exporter.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 批量分析页：一次选多个包，按队列逐个跑无头分析，汇总成一张表。
///
/// 复用 `app_analysis` 的无头管线（与 CLI 同一份解析 / 安全审计），不启动
/// 完整 GUI 解析（不渲染图标、不做资源字符串提取），避免批量时把内存和
/// CPU 拖垮。每行的安全状态保留「未审计」——AAB / IPA 无头路径不产出
/// security，不能显示成 0 条发现。
class BatchPage extends ConsumerStatefulWidget {
  /// 测试注入：返回与 `AnalysisOutcome.json` 同构的 map。
  final Future<Map<String, dynamic>?> Function(String path)? analyzer;

  /// 测试注入：返回选中的文件路径列表。
  final Future<List<String>> Function()? filePicker;

  const BatchPage({super.key, this.analyzer, this.filePicker});

  @override
  ConsumerState<BatchPage> createState() => _BatchPageState();
}

class _BatchPageState extends ConsumerState<BatchPage> {
  final List<BatchItem> _items = [];
  BatchAnalysisRunner? _runner;
  bool _running = false;
  bool _dragging = false;
  bool _clusterView = false;

  Future<List<String>> _defaultPick() async {
    final picked = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: [
        for (final extension in kPickableExtensions)
          if (!extension.contains('.')) extension,
      ],
    );
    if (picked == null) return const [];
    return [
      for (final file in picked.files)
        if (file.path case final path?) path,
    ];
  }

  Future<void> _addPaths(List<String> paths) async {
    if (paths.isEmpty) return;
    final existing = _items.map((item) => item.path).toSet();
    var added = 0;
    for (final path in paths) {
      if (existing.add(path)) {
        _items.add(BatchItem(path: path));
        added++;
      }
    }
    if (added == 0) return;
    setState(() {});
    if (!_running) await _start();
  }

  Future<void> _pick() async {
    final paths = await (widget.filePicker ?? _defaultPick)();
    if (!mounted) return;
    await _addPaths(paths);
  }

  Future<void> _start() async {
    if (_running) return;
    for (final item in _items) {
      if (item.state == BatchItemState.failed ||
          item.state == BatchItemState.cancelled) {
        item.state = BatchItemState.queued;
        item.error = null;
        item.summary = null;
      }
    }
    if (!_items.any((item) => item.state == BatchItemState.queued)) return;
    final runner = BatchAnalysisRunner(analyzer: widget.analyzer);
    _runner = runner;
    setState(() => _running = true);
    await runner.run(
      _items,
      onChanged: () {
        if (mounted) setState(() {});
      },
    );
    if (!mounted) return;
    setState(() {
      _running = false;
      _runner = null;
    });
  }

  void _stop() {
    _runner?.cancel();
  }

  void _clear() {
    _runner?.cancel();
    setState(() {
      _items.clear();
      _running = false;
      _runner = null;
    });
  }

  void _openDetail(BatchItem item) {
    if (item.state != BatchItemState.done) return;
    if (!File(item.path).existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t.batch.missing_file)),
      );
      return;
    }
    ref.read(pendingOpenRequestProvider.notifier).request(item.path);
    ref.read(shellNavigationProvider.notifier).navigate('analysis');
  }

  Future<void> _export(String format) async {
    final rows = [
      for (final item in _items)
        if (item.summary != null) item.summary!,
    ];
    if (rows.isEmpty) return;
    final now = DateTime.now();
    final content = switch (format) {
      'csv' => batchSummaryToCsv(rows),
      'json' => batchSummaryToJson(rows, generatedAt: now),
      _ => batchSummaryToHtml(rows, generatedAt: now, t: t),
    };
    String two(int value) => value.toString().padLeft(2, '0');
    final stamp = '${now.year}${two(now.month)}${two(now.day)}_'
        '${two(now.hour)}${two(now.minute)}';
    final outcome = await ReportExporter.save(
      t: t,
      dialogTitle: t.batch.export_title,
      suggestedFileName: 'appinfotool_batch_$stamp.$format',
      content: content,
      allowedExtensions: [format],
    );
    if (!mounted) return;
    if (outcome.isSaved) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t.batch.export_done)),
      );
    } else if (outcome.failure case final failure?) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failure.message)),
      );
    }
  }

  /// 聚类视图的扁平条目序列：说明 → 各组（标题 + 成员）→ 未归组。
  List<_BatchListEntry> _clusteredEntries(
    BatchClustering clustering,
    Map<String, BatchItem> byPath,
  ) {
    final entries = <_BatchListEntry>[
      _NoteEntry(t.batch.cluster_note),
    ];
    for (var i = 0; i < clustering.clusters.length; i++) {
      final cluster = clustering.clusters[i];
      entries.add(_ClusterEntry(cluster, i + 1));
      for (final summary in cluster.items) {
        final item = byPath[summary.path];
        if (item != null) entries.add(_RowEntry(item));
      }
    }
    if (clustering.unclustered.isNotEmpty) {
      entries.add(
        _SectionEntry(
          t.batch
              .cluster_unclustered(count: '${clustering.unclustered.length}'),
        ),
      );
      for (final summary in clustering.unclustered) {
        final item = byPath[summary.path];
        if (item != null) entries.add(_RowEntry(item));
      }
    }
    return entries;
  }

  @override
  Widget build(BuildContext context) {
    final visible = Visibility.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasResults = _items.any((item) => item.summary != null);
    final doneCount =
        _items.where((item) => item.state == BatchItemState.done).length;
    final hasPending = _items.any(
      (item) =>
          item.state == BatchItemState.queued ||
          item.state == BatchItemState.failed ||
          item.state == BatchItemState.cancelled,
    );
    final clustering = clusterBatchSummaries([
      for (final item in _items)
        if (item.summary != null) item.summary!,
    ]);
    final byPath = {
      for (final item in _items)
        if (item.summary != null) item.path: item,
    };
    final showClusters = _clusterView && clustering.clusters.isNotEmpty;
    final entries = showClusters
        ? _clusteredEntries(clustering, byPath)
        : [
            for (final item in _items) _RowEntry(item),
          ];

    return DropTarget(
      enable: visible,
      onDragEntered: (_) => setState(() => _dragging = true),
      onDragExited: (_) => setState(() => _dragging = false),
      onDragDone: (details) {
        setState(() => _dragging = false);
        final paths = [
          for (final file in details.files)
            if (isSupportedPackagePath(file.path)) file.path,
        ];
        _addPaths(paths);
      },
      child: Container(
        color: _dragging
            ? scheme.primaryContainer.withValues(alpha: 0.25)
            : Colors.transparent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
              child: PageHeader(
                kicker: 'WORKSPACE / BATCH',
                title: t.batch.title,
                subtitle: t.batch.subtitle,
                actions: [
                  OutlinedButton.icon(
                    onPressed: _running ? null : _pick,
                    icon: const Icon(Icons.folder_open, size: 16),
                    label: Text(t.batch.pick),
                  ),
                  const SizedBox(width: 8),
                  if (_running)
                    OutlinedButton.icon(
                      onPressed: _stop,
                      icon: const Icon(Icons.stop, size: 16),
                      label: Text(t.batch.stop),
                    )
                  else
                    FilledButton.icon(
                      onPressed: hasPending ? _start : null,
                      icon: const Icon(Icons.play_arrow, size: 16),
                      label: Text(t.batch.start),
                    ),
                  const SizedBox(width: 8),
                  PopupMenuButton<String>(
                    enabled: hasResults,
                    tooltip: t.batch.export,
                    onSelected: _export,
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'csv',
                        child: Text(t.batch.export_csv),
                      ),
                      PopupMenuItem(
                        value: 'json',
                        child: Text(t.batch.export_json),
                      ),
                      PopupMenuItem(
                        value: 'html',
                        child: Text(t.batch.export_html),
                      ),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.download_outlined, size: 16),
                          const SizedBox(width: 6),
                          Text(t.batch.export),
                        ],
                      ),
                    ),
                  ),
                  if (_items.isNotEmpty) ...[
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: t.batch.clear,
                      onPressed: _clear,
                      icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                    ),
                  ],
                ],
              ),
            ),
            if (_items.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 6),
                child: Row(
                  children: [
                    Text(
                      t.batch
                          .progress(completed: doneCount, total: _items.length),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (_running) ...[
                      const SizedBox(width: 10),
                      const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ],
                    const Spacer(),
                    if (clustering.clusters.isNotEmpty)
                      FilterChip(
                        label: Text(t.batch.cluster_toggle),
                        selected: _clusterView,
                        onSelected: (value) =>
                            setState(() => _clusterView = value),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: _items.isEmpty
                  ? _EmptyState(onPick: _pick)
                  : Column(
                      children: [
                        _HeaderRow(theme: theme),
                        Expanded(
                          child: ListView.builder(
                            padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                            itemCount: entries.length,
                            itemBuilder: (context, index) {
                              final entry = entries[index];
                              return switch (entry) {
                                _RowEntry(:final item) => _BatchRow(
                                    item: item,
                                    onTap: () => _openDetail(item),
                                  ),
                                _ClusterEntry(:final cluster, :final number) =>
                                  _ClusterHeader(
                                    cluster: cluster,
                                    number: number,
                                  ),
                                _NoteEntry(:final text) =>
                                  _NoteText(text: text),
                                _SectionEntry(:final text) =>
                                  _SectionTitle(text: text),
                              };
                            },
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 批量列表的一行条目（普通行 / 聚类标题 / 说明 / 小节标题）。
sealed class _BatchListEntry {
  const _BatchListEntry();
}

class _RowEntry extends _BatchListEntry {
  final BatchItem item;
  const _RowEntry(this.item);
}

class _ClusterEntry extends _BatchListEntry {
  final BatchCluster cluster;
  final int number;
  const _ClusterEntry(this.cluster, this.number);
}

class _NoteEntry extends _BatchListEntry {
  final String text;
  const _NoteEntry(this.text);
}

class _SectionEntry extends _BatchListEntry {
  final String text;
  const _SectionEntry(this.text);
}

class _ClusterHeader extends StatelessWidget {
  final BatchCluster cluster;
  final int number;
  const _ClusterHeader({required this.cluster, required this.number});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tags = <Widget>[
      if (cluster.sharedSigner)
        _ClusterTag(
          text: t.batch.cluster_same_signer,
          color: V4Colors.mint,
        ),
      if (cluster.sharedPackage)
        _ClusterTag(
          text: t.batch.cluster_same_package,
          color: V4Colors.blue,
        ),
      if (cluster.mixedSigners)
        _ClusterTag(
          text: t.batch.cluster_mixed_signers,
          color: V4Colors.danger,
        ),
      if (cluster.multiplePackages)
        _ClusterTag(
          text: t.batch.cluster_multi_packages,
          color: V4Colors.amber,
        ),
    ];
    return Container(
      margin: const EdgeInsets.only(top: 10, bottom: 2),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(Icons.hub_outlined, size: 14, color: scheme.primary),
          const SizedBox(width: 6),
          Text(
            t.batch.cluster_title(index: '$number'),
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              children: tags,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            t.batch.cluster_count(count: '${cluster.items.length}'),
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _ClusterTag extends StatelessWidget {
  final String text;
  final Color color;
  const _ClusterTag({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
      ),
    );
  }
}

class _NoteText extends StatelessWidget {
  final String text;
  const _NoteText({required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 4),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle({required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 4),
      child: Text(
        text,
        style: theme.textTheme.labelMedium?.copyWith(
          fontWeight: FontWeight.w700,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final VoidCallback onPick;
  const _EmptyState({required this.onPick});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 440),
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(V4Radius.card),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.layers_outlined,
              size: 40,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 12),
            Text(t.batch.empty_title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              t.batch.empty_body,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: onPick,
              icon: const Icon(Icons.folder_open, size: 16),
              label: Text(t.batch.pick),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderRow extends StatelessWidget {
  final ThemeData theme;
  const _HeaderRow({required this.theme});

  @override
  Widget build(BuildContext context) {
    final style = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w600,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 6),
      child: Row(
        children: [
          Expanded(flex: 3, child: Text(t.batch.column_file, style: style)),
          Expanded(flex: 1, child: Text(t.batch.column_platform, style: style)),
          Expanded(flex: 3, child: Text(t.batch.column_package, style: style)),
          Expanded(flex: 2, child: Text(t.batch.column_version, style: style)),
          Expanded(flex: 2, child: Text(t.batch.column_signer, style: style)),
          Expanded(flex: 3, child: Text(t.batch.column_findings, style: style)),
          Expanded(flex: 2, child: Text(t.batch.column_status, style: style)),
        ],
      ),
    );
  }
}

class _BatchRow extends StatelessWidget {
  final BatchItem item;
  final VoidCallback onTap;
  const _BatchRow({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final summary = item.summary;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final normal = theme.textTheme.bodySmall;

    String statusText() => switch (item.state) {
          BatchItemState.queued => t.batch.status_queued,
          BatchItemState.running => t.batch.status_running,
          BatchItemState.done =>
            '${t.batch.status_done}${summary != null ? ' · ${summary.elapsedMs} ms' : ''}',
          BatchItemState.failed => t.batch.status_failed,
          BatchItemState.cancelled => t.batch.status_cancelled,
        };

    Color statusColor() => switch (item.state) {
          BatchItemState.done => V4Colors.mint,
          BatchItemState.failed => V4Colors.danger,
          BatchItemState.running => V4Colors.blue,
          BatchItemState.queued ||
          BatchItemState.cancelled =>
            scheme.onSurfaceVariant,
        };

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: item.state == BatchItemState.done ? onTap : null,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: scheme.outlineVariant, width: 0.6),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: Tooltip(
                  message: item.path,
                  child: Text(
                    item.fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: normal?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              Expanded(
                flex: 1,
                child: Text(
                  (summary?.archiveType ?? summary?.platform ?? '—'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: muted,
                ),
              ),
              Expanded(
                flex: 3,
                child: Text(
                  summary?.packageId ?? '—',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: normal,
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  summary?.versionName ?? '—',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: muted,
                ),
              ),
              Expanded(
                flex: 2,
                child: Tooltip(
                  message: summary?.signerSubject ?? '',
                  child: Text(
                    summary?.signerSha256 == null
                        ? '—'
                        : '${summary!.signerSha256!.substring(0, 12)}…',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: muted,
                  ),
                ),
              ),
              Expanded(
                flex: 3,
                child: _FindingsCell(item: item),
              ),
              Expanded(
                flex: 2,
                child: Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: statusColor(),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        statusText(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FindingsCell extends StatelessWidget {
  final BatchItem item;
  const _FindingsCell({required this.item});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final summary = item.summary;
    if (item.state == BatchItemState.failed) {
      return Tooltip(
        message: item.error ?? '',
        child: Text(
          '—',
          style: theme.textTheme.bodySmall?.copyWith(
            color: V4Colors.danger,
          ),
        ),
      );
    }
    if (summary == null) {
      return Text('—', style: theme.textTheme.bodySmall);
    }
    if (summary.securityUnavailable) {
      return Text(
        t.batch.security_unavailable,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontStyle: FontStyle.italic,
        ),
      );
    }
    final parts = <Widget>[];
    for (final entry in const [
      ('p0', 'P0', V4Colors.danger),
      ('p1', 'P1', V4Colors.amber),
      ('p2', 'P2', V4Colors.blue),
      ('p3', 'P3', V4Colors.mint),
    ]) {
      final count = summary.countOf(entry.$1);
      if (count == 0) continue;
      if (parts.isNotEmpty) parts.add(const SizedBox(width: 6));
      parts.add(Text(
        '${entry.$2} $count',
        style: theme.textTheme.labelSmall?.copyWith(
          color: entry.$3,
          fontWeight: FontWeight.w700,
        ),
      ));
    }
    if (parts.isEmpty) {
      return Text(
        '0',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    }
    return Tooltip(
      message: summary.topRules.join(' · '),
      child: Row(children: parts),
    );
  }
}
