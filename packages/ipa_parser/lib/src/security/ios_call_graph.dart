import 'dart:typed_data';

import '../macho.dart';
import 'ios_sensitive_api_catalog.dart';

/// 一个函数节点。地址是虚拟地址（`__TEXT` 的 vmaddr 基准）。
class IosFunctionNode {
  final int address;

  /// 符号名（去掉前导下划线）；没有符号时为 `sub_0x<addr>`。
  final String name;

  /// 出边目标（函数地址，按地址升序）。
  final List<int> callees;

  /// 入边来源（函数地址，按地址升序）。
  final List<int> callers;

  /// 该函数里发出的调用点总数（含多次调用同一目标）。
  final int callSites;

  const IosFunctionNode({
    required this.address,
    required this.name,
    this.callees = const [],
    this.callers = const [],
    this.callSites = 0,
  });

  int get outDegree => callees.length;
  int get inDegree => callers.length;
}

/// 一个导入的敏感符号。
class IosSensitiveImport {
  final String symbol;
  final String ruleId;
  final String category;

  const IosSensitiveImport({
    required this.symbol,
    required this.ruleId,
    required this.category,
  });
}

/// 主可执行文件的直接调用关系。
///
/// 覆盖面必须说清楚，否则会被读成「完整调用图」：
/// * 只解析 **arm64/arm64e 的 `__TEXT,__text`**（AArch64 指令）；
/// * 只认 `BL`（函数调用）与 `B`（尾调用）；间接跳转（`BR`、`BLR`、
///   `objc_msgSend`）**看不到** —— Objective-C / Swift 的动态派发恰恰走这条路；
/// * 调用目标按「地址落进哪个已声明函数」归属，跨函数边界的尾调用会算到
///   前一个函数头上。
///
/// 因此这里是「静态可见的直接调用」，不是运行时调用栈。
class IosCallGraph {
  final List<IosFunctionNode> functions;

  /// 扫描到的 AArch64 指令数（含非调用指令）。
  final int instructionCount;

  /// 直接调用点总数（`BL` + `B`）。
  final int callSiteCount;

  /// 目标落在任何已声明函数之外、因此没有建边的调用点数。
  final int unresolvedCallSites;

  /// 是否因预算截断。
  final bool truncated;

  /// 导入的敏感符号（去重，按符号名排序）。
  final List<IosSensitiveImport> sensitiveImports;

  /// 符号表是否真的读到了；没读到时不把「没有敏感导入」当结论。
  final bool symbolsRead;

  const IosCallGraph({
    this.functions = const [],
    this.instructionCount = 0,
    this.callSiteCount = 0,
    this.unresolvedCallSites = 0,
    this.truncated = false,
    this.sensitiveImports = const [],
    this.symbolsRead = false,
  });

  bool get isEmpty => functions.isEmpty && callSiteCount == 0;

  IosFunctionNode? functionAt(int address) {
    for (final f in functions) {
      if (f.address == address) return f;
    }
    return null;
  }

  /// 按出度降序（同度按地址升序，保证可复现）。
  List<IosFunctionNode> topByOutgoing({int limit = 30}) {
    final sorted = [...functions]..sort((a, b) {
        final byOut = b.outDegree.compareTo(a.outDegree);
        if (byOut != 0) return byOut;
        return a.address.compareTo(b.address);
      });
    return sorted.take(limit).toList();
  }
}

/// 从 Mach-O 主可执行文件构建直接调用图。
abstract final class IosCallGraphBuilder {
  /// 指令上限：一个 20 MB 的 `__text` 大约 500 万条指令，这里留在上限之上一点，
  /// 超过就截断并如实记录，避免在 UI 线程上卡死。
  static const int defaultMaxInstructions = 8000000;

  /// 调用边上限。
  static const int defaultMaxCallSites = 400000;

  /// 从完整镜像构建；无法找到 `__text` 时返回空图并带 `symbolsRead` 事实。
  static IosCallGraph fromMachO(
    Uint8List imageBytes,
    MachOFile file, {
    int maxInstructions = defaultMaxInstructions,
    int maxCallSites = defaultMaxCallSites,
  }) {
    final image = _primaryImage(file);
    if (image == null) return const IosCallGraph();

    final text = _section(image, '__TEXT', '__text');
    if (text == null || text.fileSize <= 0) {
      return IosCallGraph(
        symbolsRead: image.symbolsRead,
        sensitiveImports: _sensitiveImports(image),
      );
    }
    final start = image.offset + text.fileOffset;
    final end = start + text.fileSize;
    if (start < 0 || end > imageBytes.length || end <= start) {
      return IosCallGraph(
        symbolsRead: image.symbolsRead,
        sensitiveImports: _sensitiveImports(image),
      );
    }
    return fromSections(
      textBytes: Uint8List.sublistView(imageBytes, start, end),
      textAddress: text.address,
      functionStarts: image.functionStarts,
      symbols: image.symbols,
      symbolsRead: image.symbolsRead,
      maxInstructions: maxInstructions,
      maxCallSites: maxCallSites,
    );
  }

  /// 纯扫描入口：给定 `__text` 字节、基址与函数起始表即可。
  static IosCallGraph fromSections({
    required Uint8List textBytes,
    required int textAddress,
    required List<int> functionStarts,
    required List<MachOSymbol> symbols,
    required bool symbolsRead,
    int maxInstructions = defaultMaxInstructions,
    int maxCallSites = defaultMaxCallSites,
  }) {
    final starts = [...functionStarts]..sort();
    final names = <int, String>{};
    for (final symbol in symbols) {
      if (symbol.isDebug || symbol.isUndefined) continue;
      final name = symbol.cName;
      if (name.isEmpty) continue;
      names.putIfAbsent(symbol.value, () => name);
    }

    final outgoing = <int, Set<int>>{};
    final siteCount = <int, int>{};
    var callSites = 0;
    var unresolved = 0;
    var instructions = 0;
    var truncated = false;

    for (var offset = 0; offset + 4 <= textBytes.length; offset += 4) {
      if (instructions >= maxInstructions || callSites >= maxCallSites) {
        truncated = true;
        break;
      }
      instructions++;
      final word = ByteData.sublistView(textBytes, offset, offset + 4)
          .getUint32(0, Endian.little);
      // BL: 100101 | imm26；B: 000101 | imm26.
      final opcode = word & 0xfc000000;
      if (opcode != 0x94000000 && opcode != 0x14000000) continue;

      final raw = word & 0x03ffffff;
      final signed = (raw & 0x02000000) != 0 ? raw - 0x04000000 : raw;
      final textEnd = textAddress + textBytes.length;
      final target = textAddress + offset + (signed << 2);
      final caller = _functionContaining(starts, textAddress + offset);
      if (caller == null) {
        unresolved++;
        continue;
      }
      // 目标必须落在 `__text` 内：函数大小未知，超出节末尾的地址不可能
      // 是本节里的函数，直接算未解析，而不是归到最后一个函数头上。
      final callee = (target >= textAddress && target < textEnd)
          ? _functionContaining(starts, target)
          : null;
      if (callee == null) {
        unresolved++;
        continue;
      }
      callSites++;
      siteCount[caller] = (siteCount[caller] ?? 0) + 1;
      outgoing.putIfAbsent(caller, () => <int>{}).add(callee);
    }

    // 调用者表：由出边反推，避免再扫一遍。
    final incoming = <int, Set<int>>{};
    for (final entry in outgoing.entries) {
      for (final callee in entry.value) {
        incoming.putIfAbsent(callee, () => <int>{}).add(entry.key);
      }
    }

    final addresses = <int>{
      ...starts,
      ...outgoing.keys,
      ...incoming.keys,
    }.toList()
      ..sort();

    final functions = <IosFunctionNode>[
      for (final address in addresses)
        IosFunctionNode(
          address: address,
          name: names[address] ?? 'sub_0x${address.toRadixString(16)}',
          callees: (outgoing[address]?.toList() ?? <int>[])..sort(),
          callers: (incoming[address]?.toList() ?? <int>[])..sort(),
          callSites: siteCount[address] ?? 0,
        ),
    ];

    return IosCallGraph(
      functions: functions,
      instructionCount: instructions,
      callSiteCount: callSites,
      unresolvedCallSites: unresolved,
      truncated: truncated,
      sensitiveImports: _sensitiveImportsFromSymbols(symbols),
      symbolsRead: symbolsRead,
    );
  }

  static MachOImage? _primaryImage(MachOFile file) {
    if (file.images.isEmpty) return null;
    // 优先 arm64/arm64e：其他架构的指令编码不同，扫出来的边没有意义。
    for (final image in file.images) {
      if (image.is64Bit && (image.cpuType == 0x0100000c)) return image;
    }
    return file.images.first;
  }

  static MachOSection? _section(MachOImage image, String segment, String name) {
    for (final seg in image.segments) {
      if (seg.name != segment) continue;
      final sec = seg.section(name);
      if (sec != null) return sec;
    }
    return null;
  }

  /// 调用点落在哪个函数里：取地址不超过它的最大函数起始。
  ///
  /// 没有函数大小信息（`LC_FUNCTION_STARTS` 只给起点），所以「落进下一个函数
  /// 之前」就是能给出的最强归属；跨函数尾调用会算到前一个函数上。
  static int? _functionContaining(List<int> starts, int address) {
    if (starts.isEmpty) return null;
    var low = 0;
    var high = starts.length - 1;
    int? candidate;
    while (low <= high) {
      final mid = (low + high) >> 1;
      if (starts[mid] <= address) {
        candidate = starts[mid];
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return candidate;
  }

  static List<IosSensitiveImport> _sensitiveImports(MachOImage image) =>
      _sensitiveImportsFromSymbols(image.symbols);

  static List<IosSensitiveImport> _sensitiveImportsFromSymbols(
    List<MachOSymbol> symbols,
  ) {
    final seen = <String>{};
    final hits = <IosSensitiveImport>[];
    for (final symbol in symbols) {
      if (!symbol.isUndefined || symbol.isDebug) continue;
      final rule = IosSensitiveApiCatalog.match(symbol.name);
      if (rule == null) continue;
      if (!seen.add(symbol.name)) continue;
      hits.add(IosSensitiveImport(
        symbol: symbol.name,
        ruleId: rule.id,
        category: rule.category,
      ));
    }
    hits.sort((a, b) => a.symbol.compareTo(b.symbol));
    return hits;
  }
}
