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

  testWidgets('没有主可执行文件时不假装有图', (tester) async {
    await tester.pumpWidget(_host(
      const IosCallGraphPanel(macho: null, bytes: null),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Main executable was not retained'),
        findsOneWidget);
  });
}
