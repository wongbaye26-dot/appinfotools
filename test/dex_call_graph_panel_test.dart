import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/theme/v4_theme.dart';
import 'package:apk_info_tool/widgets/dex_call_graph_panel.dart';
import 'package:apk_parser/apk_parser.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

DexCallGraph _graph({bool truncated = false, bool sensitive = false}) {
  // 0 = App, 1 = Network, 2 = Util
  const classes = [
    'Lcom/example/App;',
    'Lcom/example/Network;',
    'Lcom/example/Util;'
  ];
  return DexCallGraph(
    classes: classes,
    outgoing: {
      0: {1: 3, 2: 1},
      1: {2: 2},
    },
    incoming: {
      1: {0: 3},
      2: {0: 1, 1: 2},
    },
    callSiteCount: 6,
    dexCount: 1,
    truncated: truncated,
    skippedClasses: 0,
    sensitiveHits: sensitive
        ? const [
            DexSensitiveApiHit(
              callerClass: 0,
              callerMethod: 'onCreate',
              ruleId: 'installed_apps.package_manager',
              category: SensitiveApiCategory.installedApps,
              callSites: 4,
            ),
          ]
        : const [],
    upstream: sensitive
        ? const {
            'Lcom/example/App;|onCreate': [
              DexUpstreamCaller(
                callerClass: 2,
                callerMethod: 'launch',
                callSites: 1,
              ),
            ],
          }
        : const {},
  );
}

Future<void> _pump(
  WidgetTester tester, {
  required Future<DexCallGraph> Function(String) loader,
  Size size = const Size(900, 800),
}) async {
  await tester.binding.setSurfaceSize(size);
  await tester.pumpWidget(
    ProviderScope(
      child: TranslationProvider(
        child: MaterialApp(
          theme:
              buildV4Theme(seed: V4Colors.violet, brightness: Brightness.light),
          home: Scaffold(
            body: SingleChildScrollView(
              child: DexCallGraphPanel(
                packagePath: '/tmp/demo.apk',
                loader: loader,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 30));
}

void main() {
  testWidgets('展示类/边/调用点摘要，并按类名搜索', (tester) async {
    await _pump(tester, loader: (_) async => _graph());

    expect(find.text(t.dexgraph.title), findsOneWidget);
    expect(find.textContaining('3'), findsWidgets);
    expect(find.text('com.example.App'), findsOneWidget);
    expect(find.text('com.example.Network'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Network');
    await tester.pump();
    expect(find.text('com.example.Network'), findsOneWidget);
    expect(find.text('com.example.App'), findsNothing);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  });

  testWidgets('截断时明确标注，不假装完整', (tester) async {
    await _pump(tester, loader: (_) async => _graph(truncated: true));
    expect(find.text(t.dexgraph.truncated), findsOneWidget);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  });

  testWidgets('敏感调用：摘要、筛选与警告图标', (tester) async {
    await _pump(tester, loader: (_) async => _graph(sensitive: true));
    expect(
      find.textContaining(t.dexgraph.sensitive_classes(count: '1')),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);

    await tester.tap(find.text(t.dexgraph.sensitive_only));
    await tester.pump();
    expect(find.text('com.example.App'), findsOneWidget);
    expect(find.text('com.example.Util'), findsNothing);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  });

  testWidgets('详情里列出敏感 API 分类与规则', (tester) async {
    await _pump(tester, loader: (_) async => _graph(sensitive: true));
    await tester.tap(find.text('com.example.App'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    expect(find.textContaining(t.dexgraph.sensitive_section), findsOneWidget);
    expect(
      find.textContaining(t.dexgraph.cat_installed_apps),
      findsOneWidget,
    );
    expect(find.textContaining('onCreate()'), findsOneWidget);
    expect(find.textContaining('launch()'), findsOneWidget);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  });

  testWidgets('点击类显示调用者与被调用者', (tester) async {
    await _pump(tester, loader: (_) async => _graph());
    await tester.tap(find.text('com.example.Network'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));

    expect(find.textContaining(t.dexgraph.callers), findsOneWidget);
    expect(find.textContaining(t.dexgraph.callees), findsOneWidget);
    expect(find.textContaining('com.example.App'), findsWidgets);
    expect(find.textContaining('com.example.Util'), findsWidgets);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  });

  testWidgets('空图与失败都有明确文案', (tester) async {
    await _pump(
      tester,
      loader: (_) async => const DexCallGraph(
        classes: [],
        outgoing: {},
        incoming: {},
        callSiteCount: 0,
        dexCount: 0,
        truncated: false,
        skippedClasses: 0,
      ),
    );
    expect(find.text(t.dexgraph.empty), findsOneWidget);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  });

  testWidgets('读取失败显示原因', (tester) async {
    await _pump(tester, loader: (_) async => throw StateError('boom'));
    expect(find.text(t.dexgraph.failed), findsOneWidget);
    expect(find.textContaining('boom'), findsOneWidget);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  });

  group('路径查询（N 跳）', () {
    Finder dialogField() => find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        );

    Future<void> openAppDialog(WidgetTester tester) async {
      await _pump(tester, loader: (_) async => _graph());
      await tester.tap(find.text('com.example.App'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      // 路径查询在详情底部，先把对话框内容滚到底。
      await tester.scrollUntilVisible(
        find.text(t.dexgraph.path_title),
        120,
        scrollable: find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(Scrollable),
            )
            .first,
      );
    }

    testWidgets('找到 1 跳与 2 跳路径，并展示每条边的调用点数', (tester) async {
      await openAppDialog(tester);
      await tester.enterText(dialogField(), 'Util');
      await tester.tap(find.text(t.dexgraph.path_search));
      await tester.pump();

      expect(find.text(t.dexgraph.path_found(count: '2')), findsOneWidget);
      expect(
        find.text('com.example.App ×1 → com.example.Util'),
        findsOneWidget,
      );
      expect(
        find.text(
          'com.example.App ×3 → com.example.Network ×2 → com.example.Util',
        ),
        findsOneWidget,
      );
      addTearDown(() => tester.binding.setSurfaceSize(null));
    });

    testWidgets('没有匹配与匹配到多个类分别提示', (tester) async {
      await openAppDialog(tester);
      await tester.enterText(dialogField(), 'NoSuchClass');
      await tester.tap(find.text(t.dexgraph.path_search));
      await tester.pump();
      expect(find.text(t.dexgraph.path_target_missing), findsOneWidget);

      await tester.enterText(dialogField(), 'com.example');
      await tester.tap(find.text(t.dexgraph.path_search));
      await tester.pump();
      expect(find.text(t.dexgraph.path_target_ambiguous), findsOneWidget);
      addTearDown(() => tester.binding.setSurfaceSize(null));
    });

    testWidgets('切到更小跳数后重新查询，结果随之收窄', (tester) async {
      await openAppDialog(tester);
      await tester.enterText(dialogField(), 'Util');
      await tester.tap(find.text(t.dexgraph.path_hops(count: '2')));
      await tester.pump();
      await tester.tap(find.text(t.dexgraph.path_search));
      await tester.pump();
      expect(find.text(t.dexgraph.path_found(count: '2')), findsOneWidget);

      // 当前类自身：不产生 0 跳路径，明确说没找到。
      await tester.enterText(dialogField(), 'com.example.App');
      await tester.tap(find.text(t.dexgraph.path_search));
      await tester.pump();
      expect(
        find.text(t.dexgraph.path_none(hops: '2')),
        findsOneWidget,
      );
      addTearDown(() => tester.binding.setSurfaceSize(null));
    });
  });
}
