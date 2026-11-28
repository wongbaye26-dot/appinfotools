import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:ipa_parser/ipa_parser.dart';

import 'package:apk_info_tool/gen/strings.g.dart';

/// 主可执行文件的调用关系读取器；默认放到后台 isolate。
///
/// 传 `loader` 是为了测试能同步给一份图，不必在 widget 测试里真的扫二进制。
typedef IosCallGraphLoader = Future<IosCallGraph> Function(
  Uint8List bytes,
  MachOFile macho,
);

/// iOS 主可执行文件的调用关系面板。
///
/// 只展示**直接调用**（ARM64 `BL` / `B`）：ObjC 的 `objc_msgSend`、Swift 的
/// witness table 都是运行期派发，静态二进制里看不到目标，这里不猜。
class IosCallGraphPanel extends StatefulWidget {
  const IosCallGraphPanel({
    super.key,
    required this.macho,
    required this.bytes,
    this.loader,
  });

  final MachOFile? macho;
  final Uint8List? bytes;
  final IosCallGraphLoader? loader;

  @override
  State<IosCallGraphPanel> createState() => _IosCallGraphPanelState();
}

class _IosCallGraphPanelState extends State<IosCallGraphPanel> {
  IosCallGraph? _graph;
  String? _failure;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final macho = widget.macho;
    final bytes = widget.bytes;
    if (macho == null || bytes == null || bytes.isEmpty) return;
    setState(() => _loading = true);
    try {
      final loader = widget.loader ??
          (b, m) => Isolate.run(() => IosCallGraphBuilder.fromMachO(b, m));
      final graph = await loader(bytes, macho);
      if (!mounted) return;
      setState(() {
        _graph = graph;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _failure = error.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = TranslationProvider.of(context).translations;
    if (widget.macho == null || widget.bytes == null) {
      return Card(
        child: ListTile(
          title: Text(t.ios_graph.title),
          subtitle: Text(t.ios_graph.no_binary),
        ),
      );
    }
    if (_failure != null) {
      return Card(
        child: ListTile(
          title: Text(t.ios_graph.title),
          subtitle: Text(t.ios_graph.failed),
        ),
      );
    }
    final graph = _graph;
    if (graph == null || _loading) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
            children: [
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 12),
              Text(t.ios_graph.loading),
            ],
          ),
        ),
      );
    }
    final theme = Theme.of(context);
    final top = graph.topByOutgoing(limit: 20);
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
                    Icon(Icons.account_tree_outlined,
                        size: 18, color: theme.colorScheme.primary),
                    const SizedBox(width: 8),
                    Text(t.ios_graph.title,
                        style: theme.textTheme.titleSmall),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _Chip(
                        label: t.ios_graph.functions,
                        value: '${graph.functions.length}'),
                    _Chip(
                        label: t.ios_graph.call_sites,
                        value: '${graph.callSiteCount}'),
                    _Chip(
                        label: t.ios_graph.instructions,
                        value: '${graph.instructionCount}'),
                    if (graph.unresolvedCallSites > 0)
                      _Chip(
                          label: t.ios_graph.unresolved,
                          value: '${graph.unresolvedCallSites}',
                          tone: theme.colorScheme.tertiary),
                    if (graph.truncated)
                      _Chip(
                          label: t.ios_graph.truncated,
                          value: '',
                          tone: theme.colorScheme.error),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  t.ios_graph.hint,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                if (!graph.symbolsRead) ...[
                  const SizedBox(height: 6),
                  Text(
                    t.ios_graph.no_symbols,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.tertiary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (graph.sensitiveImports.isNotEmpty) ...[
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.ios_graph.sensitive_imports,
                      style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final hit in graph.sensitiveImports)
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            '${_categoryLabel(hit.category, t)} · '
                            '${hit.symbol.replaceFirst(RegExp(r'^_OBJC_CLASS_\$_'), '').replaceFirst(RegExp(r'^_'), '')}',
                            style: theme.textTheme.labelSmall,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ] else ...[
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              dense: true,
              title: Text(t.ios_graph.no_sensitive,
                  style: theme.textTheme.bodySmall),
            ),
          ),
        ],
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t.ios_graph.top_functions,
                    style: theme.textTheme.titleSmall),
                const SizedBox(height: 4),
                for (final node in top)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      node.name,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(fontFamily: 'monospace'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Text(
                      '↓${node.outDegree} ↑${node.inDegree}',
                      style: theme.textTheme.labelSmall,
                    ),
                    onTap: () => _showDetail(context, graph, node, t),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _showDetail(
    BuildContext context,
    IosCallGraph graph,
    IosFunctionNode node,
    Translations t,
  ) {
    String nameAt(int address) =>
        graph.functionAt(address)?.name ??
        'sub_0x${address.toRadixString(16)}';

    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          node.name,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 14),
        ),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(t.ios_graph.callers,
                    style: Theme.of(context).textTheme.titleSmall),
                if (node.callers.isEmpty)
                  Text(t.ios_graph.none,
                      style: Theme.of(context).textTheme.bodySmall)
                else
                  for (final address in node.callers.take(30))
                    Text('← ${nameAt(address)}',
                        style: const TextStyle(
                            fontFamily: 'monospace', fontSize: 12)),
                const SizedBox(height: 12),
                Text(t.ios_graph.callees,
                    style: Theme.of(context).textTheme.titleSmall),
                if (node.callees.isEmpty)
                  Text(t.ios_graph.none,
                      style: Theme.of(context).textTheme.bodySmall)
                else
                  for (final address in node.callees.take(30))
                    Text('→ ${nameAt(address)}',
                        style: const TextStyle(
                            fontFamily: 'monospace', fontSize: 12)),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(t.base.close),
          ),
        ],
      ),
    );
  }
}

String _categoryLabel(String category, Translations t) => switch (category) {
      'privacy' => t.ios_graph.cat_privacy,
      'credential' => t.ios_graph.cat_credential,
      'identifier' => t.ios_graph.cat_identifier,
      'hardware' => t.ios_graph.cat_hardware,
      'network' => t.ios_graph.cat_network,
      _ => category,
    };

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.value, this.tone});

  final String label;
  final String value;
  final Color? tone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: (tone ?? theme.colorScheme.primary).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        value.isEmpty ? label : '$label $value',
        style: theme.textTheme.labelSmall?.copyWith(
          color: tone ?? theme.colorScheme.primary,
          fontFamily: 'monospace',
        ),
      ),
    );
  }
}
