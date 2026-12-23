import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ipa_parser/ipa_parser.dart';

import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/widgets/ios_call_graph_panel.dart';

Uint8List _text(int base, List<int> words) {
  final bytes = Uint8List(words.length * 4);
  final data = ByteData.sublistView(bytes);
  for (var i = 0; i < words.length; i++) {
    data.setUint32(i * 4, words[i], Endian.little);
  }
  expect(base, base);
  return bytes;
}

int _bl(int pc, int target) => 0x94000000 | (((target - pc) >> 2) & 0x03ffffff);

IosCallGraph _graph() {
  const base = 0x1000;
  return IosCallGraphBuilder.fromSections(
    textBytes: _text(base, [
      _bl(base, 0x1010),
      _bl(base + 4, 0x1020),
      ...List<int>.filled(10, 0xd503201f),
    ]),
    textAddress: base,
    functionStarts: const [0x1000, 0x1010, 0x1020],
    symbols: const [
      MachOSymbol(
          name: '_OBJC_CLASS_\$_CLLocationManager',
          type: 0x01,
          sectionIndex: 0,
          value: 0),
      MachOSymbol(name: '_entry', type: 0x0f, sectionIndex: 1, value: 0x1000),
    ],
    symbolsRead: true,
  );
}

IosCallGraph _graph2() {
  const base = 0x2000;
  return IosCallGraphBuilder.fromSections(
    textBytes: _text(base, [
      _bl(base, 0x2010),
      ...List<int>.filled(10, 0xd503201f),
    ]),
    textAddress: base,
    functionStarts: const [0x2000, 0x2010],
    symbols: const [],
    symbolsRead: false,
  );
}

/// entry(0x1000) → mid(0x1010) → sink(0x1020) 的链。
IosCallGraph _chainGraph() {
  const base = 0x1000;
  return IosCallGraphBuilder.fromSections(
    textBytes: _text(base, [
      _bl(0x1000, 0x1010),
      0xd503201f,
      0xd503201f,
      0xd503201f,
      _bl(0x1010, 0x1020),
      ...List<int>.filled(11, 0xd503201f),
    ]),
    textAddress: base,
    functionStarts: const [0x1000, 0x1010, 0x1020],
    symbols: const [
      MachOSymbol(name: '_entry', type: 0x0f, sectionIndex: 1, value: 0x1000),
      MachOSymbol(name: '_mid', type: 0x0f, sectionIndex: 1, value: 0x1010),
      MachOSymbol(name: '_sink', type: 0x0f, sectionIndex: 1, value: 0x1020),
    ],
    symbolsRead: true,
  );
}

Widget _host(Widget child) => ProviderScope(
      child: TranslationProvider(
        child: MaterialApp(
          locale: const Locale('en'),
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    );

void main() {
  final macho = MachOFile(images: const []);

  testWidgets('面板显示函数/调用点、敏感导入与出度列表', (tester) async {
    await tester.pumpWidget(_host(
      IosCallGraphPanel(
        macho: macho,
        bytes: Uint8List.fromList(const [1]),
        loader: (_, __) async => _graph(),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Call graph'), findsOneWidget);
    expect(find.textContaining('Functions 3'), findsOneWidget);
    expect(find.textContaining('Call sites 2'), findsOneWidget);
    expect(find.textContaining('Privacy · CLLocationManager'), findsOneWidget);
    expect(find.text('entry'), findsOneWidget);
    expect(find.textContaining('↓2'), findsOneWidget);

    await tester.tap(find.text('entry'));
    await tester.pumpAndSettle();
    expect(find.text('Callees'), findsOneWidget);
    expect(find.text('→ sub_0x1010'), findsOneWidget);
    expect(find.text('→ sub_0x1020'), findsOneWidget);
  });

  testWidgets('多个二进制可切换，各自读各自的图', (tester) async {
    final bytesSeen = <int>[];
    await tester.pumpWidget(_host(IosCallGraphPanel(
      targets: [
        IosCallGraphTarget(
          label: 'Main executable',
          path: '',
          macho: macho,
          bytes: Uint8List.fromList(const [1]),
        ),
        IosCallGraphTarget(
          label: 'com.example.walletkit',
          path: 'Payload/Runner.app/Frameworks/Kit.framework/Kit',
          macho: macho,
          bytes: Uint8List.fromList(const [2]),
        ),
      ],
      loader: (b, _) async {
        bytesSeen.add(b.first);
        return b.first == 1 ? _graph() : _graph2();
      },
    )));
    await tester.pumpAndSettle();

    expect(find.textContaining('Functions 3'), findsOneWidget);
    expect(bytesSeen, const [1]);

    await tester.tap(find.byKey(const ValueKey('ios-call-graph-target')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('com.example.walletkit').last);
    await tester.pumpAndSettle();

    expect(find.textContaining('Functions 2'), findsOneWidget);
    expect(bytesSeen, const [1, 2]);
    expect(
      find.text('Payload/Runner.app/Frameworks/Kit.framework/Kit'),
      findsOneWidget,
    );
  });

  testWidgets('没有主可执行文件时不假装有图', (tester) async {
    await tester.pumpWidget(_host(
      const IosCallGraphPanel(macho: null, bytes: null),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Main executable was not retained'),
        findsOneWidget);
  });

  testWidgets('函数详情可查 N 跳路径', (tester) async {
    await tester.pumpWidget(_host(
      IosCallGraphPanel(
        macho: macho,
        bytes: Uint8List.fromList(const [1]),
        loader: (_, __) async => _chainGraph(),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('entry'));
    await tester.pumpAndSettle();
    expect(find.text('Path query'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('ios-path-target')),
      'sink',
    );
    await tester.tap(find.text('Find paths'));
    await tester.pumpAndSettle();

    expect(find.text('1 paths found'), findsOneWidget);
    expect(find.textContaining('entry → mid → sink'), findsOneWidget);
  });

  testWidgets('路径查询：目标不存在 / 匹配多个 / 地址目标', (tester) async {
    await tester.pumpWidget(_host(
      IosCallGraphPanel(
        macho: macho,
        bytes: Uint8List.fromList(const [1]),
        loader: (_, __) async => _chainGraph(),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('entry'));
    await tester.pumpAndSettle();

    final field = find.byKey(const ValueKey('ios-path-target'));
    await tester.enterText(field, 'nothing-here');
    await tester.tap(find.text('Find paths'));
    await tester.pumpAndSettle();
    expect(find.text('No matching function'), findsOneWidget);

    // 'i' 同时命中 mid 与 sink。
    await tester.enterText(field, 'i');
    await tester.tap(find.text('Find paths'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Multiple functions match'),
      findsOneWidget,
    );

    // 地址也可作为目标；默认 3 跳内找到 2 跳链。
    await tester.enterText(field, '0x1020');
    await tester.tap(find.text('Find paths'));
    await tester.pumpAndSettle();
    expect(find.textContaining('entry → mid → sink'), findsOneWidget);
  });
}
