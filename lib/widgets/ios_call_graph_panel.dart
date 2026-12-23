import 'dart:isolate';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:ipa_parser/ipa_parser.dart';

import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/widgets/copy_icon_button.dart';

/// 主可执行文件的调用关系读取器；默认放到后台 isolate。
///
/// 传 `loader` 是为了测试能同步给一份图，不必在 widget 测试里真的扫二进制。
typedef IosCallGraphLoader = Future<IosCallGraph> Function(
  Uint8List bytes,
  MachOFile macho,
);

/// 一个可分析的二进制：主可执行文件，或保留下来的嵌套动态库/框架。
class IosCallGraphTarget {
  const IosCallGraphTarget({
    required this.label,
    required this.path,
    required this.macho,
    required this.bytes,
  });

  /// 下拉框里显示的名字。
  final String label;

  /// 归档内路径；主可执行文件为空串。
  final String path;

  final MachOFile? macho;
  final Uint8List? bytes;

  /// 字节没保留下来（超出预算）或没解析出来时不可分析。
  bool get usable => macho != null && bytes != null && bytes!.isNotEmpty;
}

/// iOS 调用关系面板。
///
/// 只展示**直接调用**（ARM64 `BL` / `B`）：ObjC 的 `objc_msgSend`、Swift 的
/// witness table 都是运行期派发，静态二进制里看不到目标，这里不猜。
///
/// 为什么要支持多个二进制：加固/换名的动态库（如 `qbkstregiv.dylib`）里
/// 的敏感调用在主可执行文件里看不到；只画主二进制的图会把「这个库动了
/// Keychain/剪贴板」这件事漏掉。传入的 targets 由调用方按「字节是否保留」
/// 过滤，面板不假装分析没有字节的库。
class IosCallGraphPanel extends StatefulWidget {
  const IosCallGraphPanel({
    super.key,
    this.targets = const [],
    this.macho,
    this.bytes,
    this.loader,
  });

  final List<IosCallGraphTarget> targets;

  /// 兼容单二进制调用；与 [targets] 同时给出时以 [targets] 为准。
  final MachOFile? macho;
  final Uint8List? bytes;
  final IosCallGraphLoader? loader;

  @override
  State<IosCallGraphPanel> createState() => _IosCallGraphPanelState();
}

class _IosCallGraphPanelState extends State<IosCallGraphPanel> {
  final Map<String, IosCallGraph> _graphs = {};
  final Map<String, String> _failures = {};
  int _index = 0;
  bool _loading = false;

  /// 实际参与分析的二进制：只保留字节与解析都在的。
  List<IosCallGraphTarget> get _targets {
    if (widget.targets.isNotEmpty) {
      return widget.targets.where((e) => e.usable).toList(growable: false);
    }
    final macho = widget.macho;
    final bytes = widget.bytes;
    if (macho != null && bytes != null && bytes.isNotEmpty) {
      return [
        IosCallGraphTarget(
          label: '',
          path: '',
          macho: macho,
          bytes: bytes,
        ),
      ];
    }
    return const [];
  }

  String _keyOf(IosCallGraphTarget target) =>
      target.path.isEmpty ? '<main>' : target.path;

  @override
  void initState() {
    super.initState();
    if (_targets.isNotEmpty) _load(_targets.first);
  }

  Future<void> _load(IosCallGraphTarget target) async {
    final key = _keyOf(target);
    if (_graphs.containsKey(key)) return;
    setState(() => _loading = true);
    try {
      final loader = widget.loader ??
          (b, m) => Isolate.run(() => IosCallGraphBuilder.fromMachO(b, m));
      final graph = await loader(target.bytes!, target.macho!);
      if (!mounted) return;
      setState(() {
        _graphs[key] = graph;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _failures[key] = error.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = TranslationProvider.of(context).translations;
    final targets = _targets;
    if (targets.isEmpty) {
      return Card(
        child: ListTile(
          title: Text(t.ios_graph.title),
          subtitle: Text(t.ios_graph.no_binary),
        ),
      );
    }
    final selected = targets[_index.clamp(0, targets.length - 1)];
    final key = _keyOf(selected);
    if (_failures.containsKey(key)) {
      return Card(
        child: ListTile(
          title: Text(t.ios_graph.title),
          subtitle: Text(t.ios_graph.failed),
        ),
      );
    }
    final graph = _graphs[key];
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
                    Text(t.ios_graph.title, style: theme.textTheme.titleSmall),
                  ],
                ),
                if (targets.length > 1) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<int>(
                    key: const ValueKey('ios-call-graph-target'),
                    initialValue: _index,
                    decoration: InputDecoration(
                      labelText: t.ios_graph.target_label,
                      isDense: true,
                      border: const OutlineInputBorder(),
                    ),
                    items: [
                      for (var i = 0; i < targets.length; i++)
                        DropdownMenuItem(
                          value: i,
                          child: Text(
                            targets[i].label.isEmpty
                                ? _pathLabel(targets[i].path)
                                : targets[i].label,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) {
                      if (value == null || value == _index) return;
                      setState(() => _index = value);
                      _load(targets[value]);
                    },
                  ),
                ],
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
                if (selected.path.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: SelectableText(
                          selected.path,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontFamily: 'monospace',
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      CopyIconButton(text: selected.path, iconSize: 12),
                    ],
                  ),
                ],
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
                    title: Row(
                      children: [
                        Expanded(
                          child: Text(
                            node.name,
                            style: theme.textTheme.bodySmall
                                ?.copyWith(fontFamily: 'monospace'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        CopyIconButton(text: node.name, iconSize: 12),
                      ],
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
    showDialog<void>(
      context: context,
      builder: (_) => _IosFunctionDetailDialog(graph: graph, node: node),
    );
  }
}

/// 单个函数的详情：调用者 / 被调用者 + N 跳路径查询。
///
/// 路径查询与 Android 的 `DexCallGraph.findPaths` 同口径：只走直接调用边、
/// 逐层加深、简单路径防环、预算用尽置截断。
class _IosFunctionDetailDialog extends StatefulWidget {
  const _IosFunctionDetailDialog({required this.graph, required this.node});

  final IosCallGraph graph;
  final IosFunctionNode node;

  @override
  State<_IosFunctionDetailDialog> createState() =>
      _IosFunctionDetailDialogState();
}

class _IosFunctionDetailDialogState extends State<_IosFunctionDetailDialog> {
  final TextEditingController _targetController = TextEditingController();
  int _hops = 3;
  IosPathResult? _result;
  String? _message;

  @override
  void dispose() {
    _targetController.dispose();
    super.dispose();
  }

  String _nameAt(int address) =>
      widget.graph.functionAt(address)?.name ??
      'sub_0x${address.toRadixString(16)}';

  /// 返回目标函数地址；-1 = 没有匹配；-2 = 匹配到多个。
  int _resolveTarget(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return -1;
    // 地址：`0x1010` 或 `sub_0x1010`。
    final hex = q.startsWith('0x')
        ? q.substring(2)
        : (q.startsWith('sub_0x') ? q.substring(6) : null);
    if (hex != null) {
      final address = int.tryParse(hex, radix: 16);
      if (address != null && widget.graph.functionAt(address) != null) {
        return address;
      }
    }
    final exact = <int>[];
    for (final f in widget.graph.functions) {
      if (f.name.toLowerCase() == q) exact.add(f.address);
    }
    if (exact.length == 1) return exact.single;
    if (exact.length > 1) return -2;
    final matches = <int>[];
    for (final f in widget.graph.functions) {
      if (f.name.toLowerCase().contains(q)) matches.add(f.address);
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
        _message = t.ios_graph.path_target_missing;
      });
      return;
    }
    if (target == -2) {
      setState(() {
        _result = null;
        _message = t.ios_graph.path_target_ambiguous;
      });
      return;
    }
    final result = widget.graph.findPaths(
      widget.node.address,
      target,
      maxHops: _hops,
    );
    setState(() {
      _result = result;
      _message = null;
    });
  }

  String _formatPath(IosCallPath path) =>
      path.addresses.map(_nameAt).join(' → ');

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final theme = Theme.of(context);
    final node = widget.node;
    return AlertDialog(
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
              Text(t.ios_graph.callers, style: theme.textTheme.titleSmall),
              if (node.callers.isEmpty)
                Text(t.ios_graph.none, style: theme.textTheme.bodySmall)
              else
                for (final address in node.callers.take(30))
                  Text('← ${_nameAt(address)}',
                      style: const TextStyle(
                          fontFamily: 'monospace', fontSize: 12)),
              const SizedBox(height: 12),
              Text(t.ios_graph.callees, style: theme.textTheme.titleSmall),
              if (node.callees.isEmpty)
                Text(t.ios_graph.none, style: theme.textTheme.bodySmall)
              else
                for (final address in node.callees.take(30))
                  Text('→ ${_nameAt(address)}',
                      style: const TextStyle(
                          fontFamily: 'monospace', fontSize: 12)),
              const SizedBox(height: 12),
              _pathQuery(context, t, theme),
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
    );
  }

  Widget _pathQuery(BuildContext context, Translations t, ThemeData theme) {
    final scheme = theme.colorScheme;
    final result = _result;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(t.ios_graph.path_title, style: theme.textTheme.titleSmall),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('ios-path-target'),
                controller: _targetController,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: t.ios_graph.path_hint,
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
              child: Text(t.ios_graph.path_search),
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
                label: Text(t.ios_graph.path_hops(count: '$hops')),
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
              t.ios_graph.path_none(hops: '$_hops'),
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            )
          else ...[
            Row(
              children: [
                Text(
                  t.ios_graph.path_found(count: '${result.paths.length}'),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                if (result.truncated) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      t.ios_graph.path_truncated,
                      style: theme.textTheme.labelSmall
                          ?.copyWith(color: scheme.tertiary),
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
                  style: theme.textTheme.bodySmall
                      ?.copyWith(fontFamily: 'monospace'),
                ),
              ),
          ],
        ],
      ],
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

String _pathLabel(String path) {
  if (path.isEmpty) return path;
  final slash = path.lastIndexOf('/');
  return slash < 0 ? path : path.substring(slash + 1);
}
