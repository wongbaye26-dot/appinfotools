import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/theme/v4_theme.dart';
import 'package:apk_info_tool/widgets/dex_call_graph_panel.dart';
import 'package:apk_parser/apk_parser.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

DexCallGraph _graph({bool truncated = false}) {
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
}
