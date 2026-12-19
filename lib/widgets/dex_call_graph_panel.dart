import 'package:apk_parser/apk_parser.dart';
import 'package:material_ui/material_ui.dart';

import '../gen/strings.g.dart';
import '../theme/v4_theme.dart';
import '../utils/dex_call_graph_service.dart';
import 'copy_icon_button.dart';

/// DEX 类级调用关系面板。
///
/// 只展示**静态引用**：某个方法体里出现了 `invoke-*` 指向另一个类。措辞上
/// 不写「调用链」—— 反射、接口分发、条件分支都会让实际执行路径不同。
class DexCallGraphPanel extends StatefulWidget {
  /// 安装包路径。
  final String packagePath;

  /// 测试可注入；生产走 [DexCallGraphService.load]。
  final Future<DexCallGraph> Function(String path)? loader;

  const DexCallGraphPanel({super.key, required this.packagePath, this.loader});

  @override
  State<DexCallGraphPanel> createState() => _DexCallGraphPanelState();
}

class _DexCallGraphPanelState extends State<DexCallGraphPanel> {
  DexCallGraph? _graph;
  String? _error;
  bool _loading = true;
  String _query = '';
  bool _onlySensitive = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final loader = widget.loader ?? DexCallGraphService.load;
      final graph = await loader(widget.packagePath);
      if (!mounted) return;
      setState(() {
        _graph = graph;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '$error';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (_loading) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 12),
              Text(t.dexgraph.loading),
            ],
          ),
        ),
      );
    }
    if (_error != null) {
      return Card(
        child: ListTile(
          leading: Icon(Icons.error_outline, color: scheme.error),
          title: Text(t.dexgraph.failed),
          subtitle: SelectableText(
            _error!,
            maxLines: 3,
            style: theme.textTheme.bodySmall,
          ),
        ),
      );
    }
    final graph = _graph!;
    if (graph.isEmpty) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.account_tree_outlined),
          title: Text(t.dexgraph.title),
          subtitle: Text(t.dexgraph.empty),
        ),
      );
    }

    final edgeCount =
        graph.outgoing.values.fold<int>(0, (sum, map) => sum + map.length);
    final rows = _filteredRows(graph);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.account_tree_outlined,
                      size: 18,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      t.dexgraph.title,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const Spacer(),
                    if (graph.truncated)
                      _Chip(
                        text: t.dexgraph.truncated,
                        color: V4Colors.amber,
                      ),
                    if (graph.sensitiveTruncated) ...[
                      const SizedBox(width: 6),
                      _Chip(
                        text: t.dexgraph.sensitive_truncated,
                        color: V4Colors.amber,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  t.dexgraph.hint,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _Chip(
                      text: t.dexgraph.sensitive_classes(
                        count: '${graph.sensitiveClassIndices.length}',
                      ),
                      color: V4Colors.danger,
                    ),
                    _Chip(
                      text: t.dexgraph.sensitive_calls(
                        count:
                            '${graph.sensitiveHits.fold<int>(0, (sum, hit) => sum + hit.callSites)}',
                      ),
                      color: V4Colors.danger,
                    ),
                    _Chip(
                      text:
                          t.dexgraph.classes(count: '${graph.classes.length}'),
                      color: scheme.primary,
                    ),
                    _Chip(
                      text: t.dexgraph.edges(count: '$edgeCount'),
                      color: scheme.secondary,
                    ),
                    _Chip(
                      text: t.dexgraph.call_sites(
                        count: '${graph.callSiteCount}',
                      ),
                      color: scheme.tertiary,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search, size: 18),
                    hintText: t.dexgraph.search_hint,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onChanged: (value) => setState(() => _query = value),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    FilterChip(
                      label: Text(t.dexgraph.sensitive_only),
                      selected: _onlySensitive,
                      onSelected: (value) =>
                          setState(() => _onlySensitive = value),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                if (rows.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      t.dexgraph.no_match,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  )
                else
                  for (final row in rows)
                    InkWell(
                      onTap: () => _showDetail(graph, row),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            if (graph.sensitiveClassIndices.contains(
                              graph.classes.indexOf(row.descriptor),
                            )) ...[
                              const Icon(
                                Icons.warning_amber_rounded,
                                size: 14,
                                color: V4Colors.danger,
                              ),
                              const SizedBox(width: 6),
                            ],
                            Expanded(
                              child: Text(
                                _simpleName(row.descriptor),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            CopyIconButton(text: row.descriptor, iconSize: 12),
                            const SizedBox(width: 4),
                            Text(
                              '↓${row.outClasses} ↑${row.inClasses}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  List<DexClassNode> _filteredRows(DexCallGraph graph) {
    final query = _query.trim().toLowerCase();
    final sensitive = graph.sensitiveClassIndices;
    final nodes = graph
        .topByOutgoing(limit: 400)
        .where((node) =>
            !_onlySensitive ||
            sensitive.contains(graph.classes.indexOf(node.descriptor)))
        .where((node) =>
            query.isEmpty || node.descriptor.toLowerCase().contains(query));
    return nodes.take(50).toList(growable: false);
  }

  void _showDetail(DexCallGraph graph, DexClassNode node) {
    final index = graph.classes.indexOf(node.descriptor);
    showDialog<void>(
      context: context,
      builder: (_) => _DetailDialog(
        graph: graph,
        index: index,
        descriptor: node.descriptor,
        callers: graph.callersOf(index),
        callees: graph.calleesOf(index),
        sensitiveHits: [
          for (final hit in graph.sensitiveHitsOf(index))
            _SensitiveWithUpstream(hit: hit, upstream: graph.upstreamOf(hit)),
        ],
      ),
    );
  }
}

class _DetailDialog extends StatefulWidget {
  final DexCallGraph graph;
  final int index;
  final String descriptor;
  final List<DexClassCallEdge> callers;
  final List<DexClassCallEdge> callees;
  final List<_SensitiveWithUpstream> sensitiveHits;

  const _DetailDialog({
    required this.graph,
    required this.index,
    required this.descriptor,
    required this.callers,
    required this.callees,
    required this.sensitiveHits,
  });

  @override
  State<_DetailDialog> createState() => _DetailDialogState();
}

class _DetailDialogState extends State<_DetailDialog> {
  final TextEditingController _targetController = TextEditingController();
  int _hops = 3;
  DexPathResult? _result;
  String? _message;

  List<String> get _classes => widget.graph.classes;

  @override
  void dispose() {
    _targetController.dispose();
    super.dispose();
  }

  /// 返回目标类下标；-1 = 没有匹配；-2 = 匹配到多个。
  int _resolveTarget(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return -1;
    for (var i = 0; i < _classes.length; i++) {
      if (_simpleName(_classes[i]).toLowerCase() == q) return i;
    }
    final matches = <int>[];
    for (var i = 0; i < _classes.length; i++) {
      final simple = _simpleName(_classes[i]).toLowerCase();
      if (simple.contains(q) || _classes[i].toLowerCase().contains(q)) {
        matches.add(i);
      }
    }
    if (matches.isEmpty) return -1;
    if (matches.length > 1) return -2;
    return matches.single;
  }

  void _runQuery() {
    final t = context.t;
    final query = _targetController.text.trim();
    if (query.isEmpty) {
      setState(() {
        _result = null;
        _message = null;
      });
      return;
    }
    final target = _resolveTarget(query);
    if (target == -1) {
      setState(() {
        _result = null;
        _message = t.dexgraph.path_target_missing;
      });
      return;
    }
    if (target == -2) {
      setState(() {
        _result = null;
        _message = t.dexgraph.path_target_ambiguous;
      });
      return;
    }
    final result = widget.graph.findPaths(
      widget.index,
      target,
      maxHops: _hops,
    );
    setState(() {
      _result = result;
      _message = null;
    });
  }

  String _formatPath(DexCallPath path) {
    final buffer = StringBuffer();
    for (var i = 0; i < path.classes.length; i++) {
      if (i > 0) buffer.write(' → ');
      buffer.write(_simpleName(_classes[path.classes[i]]));
      if (i < path.callSites.length) buffer.write(' ×${path.callSites[i]}');
    }
    return buffer.toString();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(
        _simpleName(widget.descriptor),
        style: theme.textTheme.titleSmall?.copyWith(
          fontFamily: 'monospace',
          fontSize: 13,
        ),
      ),
      content: SizedBox(
        width: 560,
        height: 420,
        child: ListView(
          children: [
            if (widget.sensitiveHits.isNotEmpty) ...[
              _section(
                context,
                t.dexgraph.sensitive_section,
                [
                  for (final item in widget.sensitiveHits) ...[
                    '${_categoryLabel(item.hit.category, t)} · ${item.hit.ruleId}',
                    '  ${item.hit.callerMethod}() ×${item.hit.callSites}',
                    for (final caller in item.upstream)
                      '    ← ${_simpleName(_classes[caller.callerClass])}'
                          '.${caller.callerMethod}() ×${caller.callSites}',
                  ],
                ],
                color: V4Colors.danger,
              ),
              const SizedBox(height: 12),
            ],
            _section(context, t.dexgraph.callers, [
              for (final edge in widget.callers)
                '${_simpleName(_classes[edge.caller])}  ×${edge.callSites}',
            ]),
            const SizedBox(height: 12),
            _section(context, t.dexgraph.callees, [
              for (final edge in widget.callees)
                '${_simpleName(_classes[edge.callee])}  ×${edge.callSites}',
            ]),
            const SizedBox(height: 12),
            _pathQuery(context, t, theme),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t.dexgraph.close),
        ),
      ],
    );
  }

  Widget _pathQuery(BuildContext context, Translations t, ThemeData theme) {
    final scheme = theme.colorScheme;
    final result = _result;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          t.dexgraph.path_title,
          style: theme.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _targetController,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: t.dexgraph.path_hint,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onSubmitted: (_) => _runQuery(),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _runQuery,
              child: Text(t.dexgraph.path_search),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final hops in const [2, 3, 4])
              ChoiceChip(
                label: Text(t.dexgraph.path_hops(count: '$hops')),
                selected: _hops == hops,
                onSelected: (_) {
                  setState(() => _hops = hops);
                  if (_result != null || _message != null) _runQuery();
                },
              ),
          ],
        ),
        if (_message != null) ...[
          const SizedBox(height: 8),
          Text(
            _message!,
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
          ),
        ],
        if (result != null) ...[
          const SizedBox(height: 8),
          if (result.paths.isEmpty)
            Text(
              t.dexgraph.path_none(hops: '$_hops'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            )
          else ...[
            Row(
              children: [
                Text(
                  t.dexgraph.path_found(count: '${result.paths.length}'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (result.truncated) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      t.dexgraph.path_truncated,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: V4Colors.amber,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 4),
            for (final path in result.paths)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: SelectableText(
                  _formatPath(path),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: 'monospace',
                  ),
                ),
              ),
          ],
        ],
      ],
    );
  }

  Widget _section(
    BuildContext context,
    String title,
    List<String> rows, {
    Color? color,
  }) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$title (${rows.length})',
          style: theme.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
        const SizedBox(height: 4),
        if (rows.isEmpty)
          Text('—', style: theme.textTheme.bodySmall)
        else
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: SelectableText(
                row,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                ),
              ),
            ),
      ],
    );
  }
}

class _SensitiveWithUpstream {
  final DexSensitiveApiHit hit;
  final List<DexUpstreamCaller> upstream;

  const _SensitiveWithUpstream({required this.hit, required this.upstream});
}

class _Chip extends StatelessWidget {
  final String text;
  final Color color;

  const _Chip({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
      ),
    );
  }
}

String _categoryLabel(SensitiveApiCategory category, Translations t) {
  switch (category) {
    case SensitiveApiCategory.location:
      return t.dexgraph.cat_location;
    case SensitiveApiCategory.camera:
      return t.dexgraph.cat_camera;
    case SensitiveApiCategory.microphone:
      return t.dexgraph.cat_microphone;
    case SensitiveApiCategory.contacts:
      return t.dexgraph.cat_contacts;
    case SensitiveApiCategory.sms:
      return t.dexgraph.cat_sms;
    case SensitiveApiCategory.callLog:
      return t.dexgraph.cat_call_log;
    case SensitiveApiCategory.deviceId:
      return t.dexgraph.cat_device_id;
    case SensitiveApiCategory.installedApps:
      return t.dexgraph.cat_installed_apps;
    case SensitiveApiCategory.clipboard:
      return t.dexgraph.cat_clipboard;
    case SensitiveApiCategory.accessibility:
      return t.dexgraph.cat_accessibility;
    case SensitiveApiCategory.screenCapture:
      return t.dexgraph.cat_screen_capture;
    case SensitiveApiCategory.accounts:
      return t.dexgraph.cat_accounts;
    case SensitiveApiCategory.notification:
      return t.dexgraph.cat_notification;
    case SensitiveApiCategory.bluetooth:
      return t.dexgraph.cat_bluetooth;
    case SensitiveApiCategory.wifi:
      return t.dexgraph.cat_wifi;
    case SensitiveApiCategory.calendar:
      return t.dexgraph.cat_calendar;
    case SensitiveApiCategory.biometric:
      return t.dexgraph.cat_biometric;
  }
}

String _simpleName(String descriptor) {
  if (descriptor.length > 2 &&
      descriptor.startsWith('L') &&
      descriptor.endsWith(';')) {
    return descriptor.substring(1, descriptor.length - 1).replaceAll('/', '.');
  }
  return descriptor;
}
