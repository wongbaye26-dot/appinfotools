import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/pages/batch_page.dart';
import 'package:apk_info_tool/pages/history_page.dart';
import 'package:apk_info_tool/pages/home_page.dart';
import 'package:apk_info_tool/pages/install_page.dart';
import 'package:apk_info_tool/pages/setting_page.dart';
import 'package:apk_info_tool/providers/parsed_file_cache.dart';
import 'package:apk_info_tool/ui/diff/diff_page.dart';
import 'package:apk_info_tool/ui/overview/overview_page.dart';
import 'package:apk_info_tool/ui/shell/shell_navigation.dart';
import 'package:apk_info_tool/ui/shell/sidebar.dart';
import 'package:apk_info_tool/ui/shell/v4_top_bar.dart';
import 'package:apk_info_tool/utils/run_trace.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 应用全局外壳（V4 · Paper & Signal）。
///
/// 视觉结构：
/// - 暖纸工作区 + 极淡点阵；
/// - 左侧浮动白色侧边栏（宽 [kSidebarWidth]，可收至 [kSidebarCollapsedWidth]）；
/// - 右侧顶部命令条（位置 / 当前目标状态 / 版本）+ 页面内容。
///
/// 页面仍各自管理 `Scaffold` 与页内 `PageHeader`；外壳只负责 navigational
/// chrome，业务解析、导出、安装流程一行未动。
///
/// 主内容区通过 [IndexedStack] 保持各页面状态，切换时不丢失解析进度。
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  // 落地页仍是「概览」：Hero / 拖放 / 最近文件都在这里。
  String _selectedNavId = 'overview';

  /// 用户主动收起侧栏。窄窗口下会强制进入图标栏，不覆盖这个选择。
  bool _collapsed = false;

  /// 上次运行是否异常结束（没有走到 clean 标记）。只在本次会话提示一次。
  bool _checkedCrashTrace = false;

  static const _pageKeys = [
    'overview',
    'analysis',
    'batch',
    'history',
    'install',
    'diff',
    'settings'
  ];

  late final List<Widget> _pages;

  @override
  void initState() {
    super.initState();
    _pages = [
      const OverviewPage(),
      const HomePage(),
      const BatchPage(),
      const HistoryPage(),
      const InstallPage(),
      const DiffPage(),
      const SettingPage(),
    ];

    // 差异页的数据源靠监听解析结果累积；必须在外壳创建时唤醒。
    ref.read(parsedFileCacheProvider);
    ref.read(parsedFileIconsProvider);

    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowCrashTrace());
  }

  void _onNavSelected(String id) {
    if (_selectedNavId == id) return;
    setState(() {
      _selectedNavId = id;
    });
  }

  /// 上次没正常退出时，把最后几个阶段摆给用户。
  ///
  /// 为什么不静默写日志：Windows 的「解析完就消失」在 Dart 层没有异常，
  /// 用户手里没有任何可发的东西。把断点直接显示出来，才能让人复述问题。
  Future<void> _maybeShowCrashTrace() async {
    if (_checkedCrashTrace || !mounted) return;
    _checkedCrashTrace = true;
    final report = await RunTrace.lastUncleanReport();
    if (report == null || report.isEmpty || !mounted) return;
    final nativeLines = await RunTrace.nativeTraceTail();
    if (!mounted) return;
    final t = Translations.of(context);
    final path = RunTrace.filePath ?? '';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.monitor_heart_outlined),
            const SizedBox(width: 10),
            Text(t.trace.unclean_title),
          ],
        ),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t.trace.unclean_hint),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 180),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color:
                      Theme.of(dialogContext).colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    report,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                    ),
                  ),
                ),
              ),
              if (nativeLines.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  t.trace.native_title,
                  style: Theme.of(dialogContext).textTheme.bodySmall,
                ),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(maxHeight: 140),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color:
                        Theme.of(dialogContext).colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      nativeLines.join('\n'),
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                      ),
                    ),
                  ),
                ),
              ],
              if (path.isNotEmpty) ...[
                const SizedBox(height: 10),
                SelectableText(
                  t.trace.unclean_path(path: path),
                  style: Theme.of(dialogContext).textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.copy_all_outlined, size: 16),
            onPressed: () async {
              // Dart 与原生两段一起复制：只发一段时我还得再问一次。
              final buffer = StringBuffer(report);
              if (nativeLines.isNotEmpty) {
                buffer
                  ..writeln()
                  ..writeln('--- ${t.trace.native_title} ---')
                  ..writeln(nativeLines.join('\n'));
              }
              await Clipboard.setData(ClipboardData(text: buffer.toString()));
              if (!dialogContext.mounted) return;
              ScaffoldMessenger.of(dialogContext).showSnackBar(
                SnackBar(content: Text(t.trace.copied)),
              );
            },
            label: Text(t.trace.copy_all),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(t.base.close),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 标记「这一帧已经画完」：与 overview.build.done 配合，能把崩溃分成
    // 「布局期（只到 build.done）」和「栅格期（painted 之后）」两段。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final size = MediaQuery.sizeOf(context);
      RunTrace.markOnce(
          'shell.painted ${size.width.toInt()}x${size.height.toInt()}');
    });

    ref.listen(shellNavigationProvider, (prev, next) {
      if (prev != null && prev.seq == next.seq) return;
      if (_pageKeys.contains(next.target) && _selectedNavId != next.target) {
        setState(() => _selectedNavId = next.target);
      }
    });

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < kSidebarCompactBreakpoint;
    final collapsed = _collapsed || compact;
    final selectedIndex = _pageKeys.indexOf(_selectedNavId);

    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: V4DotGridPainter(
                  scheme.onSurface.withValues(
                    alpha: theme.brightness == Brightness.dark ? 0.05 : 0.028,
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 22, 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppSidebar(
                    selectedId: _selectedNavId,
                    onItemSelected: _onNavSelected,
                    collapsed: collapsed,
                    onToggleCollapsed: compact
                        ? null
                        : () => setState(() => _collapsed = !_collapsed),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(
                      children: [
                        V4TopBar(selectedId: _selectedNavId),
                        const SizedBox(height: 4),
                        Expanded(
                          child: IndexedStack(
                            index: selectedIndex,
                            children: [
                              for (var i = 0; i < _pages.length; i++)
                                TickerMode(
                                  enabled: i == selectedIndex,
                                  child: _pages[i],
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
