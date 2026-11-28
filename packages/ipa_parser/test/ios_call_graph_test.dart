import 'dart:typed_data';

import 'package:ipa_parser/ipa_parser.dart';
import 'package:test/test.dart';

Uint8List _text(int base, List<int> words) {
  final bytes = Uint8List(words.length * 4);
  final data = ByteData.sublistView(bytes);
  for (var i = 0; i < words.length; i++) {
    data.setUint32(i * 4, words[i], Endian.little);
  }
  expect(base, base);
  return bytes;
}

int _bl(int pc, int target) {
  final imm = (target - pc) >> 2;
  return 0x94000000 | (imm & 0x03ffffff);
}

int _b(int pc, int target) {
  final imm = (target - pc) >> 2;
  return 0x14000000 | (imm & 0x03ffffff);
}

void main() {
  const base = 0x1000;

  test('BL / B 建边，按出度排序，尾调用也算边', () {
    final graph = IosCallGraphBuilder.fromSections(
      textBytes: _text(base, [
        _bl(base, 0x1010),
        _bl(base + 4, 0x1020),
        0xd503201f,
        0xd503201f,
        _b(0x1010, base),
        ...List<int>.filled(7, 0xd503201f),
      ]),
      textAddress: base,
      functionStarts: const [0x1000, 0x1010, 0x1020],
      symbols: const [
        MachOSymbol(name: '_entry', type: 0x0f, sectionIndex: 1, value: 0x1000),
      ],
      symbolsRead: true,
    );

    expect(graph.callSiteCount, 3);
    expect(graph.unresolvedCallSites, 0);
    final top = graph.topByOutgoing();
    expect(top.first.address, 0x1000);
    expect(top.first.outDegree, 2);
    expect(top.first.callSites, 2);
    expect(graph.functionAt(0x1010)!.callees, [0x1000]);
    expect(graph.functionAt(0x1000)!.name, 'entry');
  });

  test('目标落在函数表之外时不建边，并计入未解析', () {
    final graph = IosCallGraphBuilder.fromSections(
      textBytes: _text(base, [
        _bl(base, 0x9000),
        ...List<int>.filled(11, 0xd503201f),
      ]),
      textAddress: base,
      functionStarts: const [0x1000],
      symbols: const [],
      symbolsRead: true,
    );
    expect(graph.callSiteCount, 0);
    expect(graph.unresolvedCallSites, 1);
  });

  test('超出指令预算时 truncated 为真，不静默丢边', () {
    final graph = IosCallGraphBuilder.fromSections(
      textBytes: _text(base, [
        _bl(base, 0x1010),
        _bl(base + 4, 0x1010),
        ...List<int>.filled(10, 0xd503201f),
      ]),
      textAddress: base,
      functionStarts: const [0x1000, 0x1010],
      symbols: const [],
      symbolsRead: true,
      maxInstructions: 1,
    );
    expect(graph.truncated, isTrue);
    expect(graph.callSiteCount, 1);
  });

  test('未定义符号里命中敏感 API，且只记一次', () {
    final graph = IosCallGraphBuilder.fromSections(
      textBytes: _text(base, [0xd503201f]),
      textAddress: base,
      functionStarts: const [0x1000],
      symbols: const [
        MachOSymbol(
            name: '_OBJC_CLASS_\$_CLLocationManager',
            type: 0x01,
            sectionIndex: 0,
            value: 0),
        MachOSymbol(
            name: '_OBJC_CLASS_\$_CLLocationManager',
            type: 0x01,
            sectionIndex: 0,
            value: 0),
        MachOSymbol(
            name: '_OBJC_CLASS_\$_CNContactStore',
            type: 0x01,
            sectionIndex: 0,
            value: 0),
        MachOSymbol(name: '_main', type: 0x0f, sectionIndex: 2, value: 0x2000),
      ],
      symbolsRead: true,
    );

    expect(graph.sensitiveImports.map((e) => e.ruleId).toList(),
        ['location', 'contacts']);
    expect(graph.sensitiveImports.length, 2);
  });

  test('没有 __text 时返回空图但保留「符号是否读到」', () {
    final file = MachOFile(images: const [
      MachOImage(
        offset: 0,
        size: 0,
        byteOrder: MachOByteOrder.little,
        is64Bit: true,
        cpuType: 0x0100000c,
        cpuSubtype: 2,
        fileType: MachOFileType.dylib,
        loadCommandCount: 0,
        loadCommandsSize: 0,
        flags: 0,
        segments: [],
        symbolsRead: false,
      ),
    ]);
    final graph = IosCallGraphBuilder.fromMachO(Uint8List(0), file);
    expect(graph.isEmpty, isTrue);
    expect(graph.symbolsRead, isFalse);
  });
}
