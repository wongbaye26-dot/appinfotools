// URL / 域名去混淆候选（静态推导）。
//
// ## 边界
//
// 加固应用常把域名藏在 base64 / hex / 反转字符串里，直接扫明文会漏掉。
// 这里只做**单层、可逆、标准**的解码：base64、base64url、hex、整串反转。
// 解码结果必须**整体**是 URL 或主机名才收录 —— 不把「解码后某处含一个
// 像域名的片段」当线索，避免把 base64 资源、证书、压缩数据炸成候选。
//
// 产出与 [NetworkClue] 严格分开：`NetworkClue` 是包里**字面写着**的，
// 本类型是「由 X 解码得到」的**候选**，不证明运行时访问，也不代表事实。

import 'dart:convert';
import 'dart:typed_data';

import 'network_facts.dart';
import 'network_endpoints.dart';

/// 解码方式。
enum NetworkDecodeEncoding {
  base64,
  base64Url,
  hex,
  reversed;

  static NetworkDecodeEncoding? fromName(String? value) {
    for (final encoding in values) {
      if (encoding.name == value) return encoding;
    }
    return null;
  }
}

/// 一条由解码推导得到的网络线索**候选**。
class DerivedNetworkClue {
  /// 稳定 ID，由类型、值、编码、来源路径派生；同一输入跨报告一致。
  final String id;

  final NetworkClueType type;

  /// 解码后得到的 URL / 主机名 / IPv4。
  final String value;

  /// 得到该候选的解码方式。
  final NetworkDecodeEncoding encoding;

  /// 原始编码串的截断片段，只用于人工核对。
  final String sourceSnippet;

  /// 来源制品路径（DEX 文件名、Mach-O/文件路径）；未知时为 null。
  final String? sourcePath;

  const DerivedNetworkClue({
    required this.id,
    required this.type,
    required this.value,
    required this.encoding,
    required this.sourceSnippet,
    this.sourcePath,
  });

  /// FNV-1a 64 位；与 [NetworkClue.createId] 同一思路。
  static String createId({
    required NetworkClueType type,
    required String value,
    required NetworkDecodeEncoding encoding,
    String? sourcePath,
  }) {
    var hash = 0xcbf29ce484222325;
    void feed(String text) {
      for (final unit in text.codeUnits) {
        hash ^= unit;
        hash = (hash * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
      }
    }

    feed(type.name);
    feed('|');
    feed(value);
    feed('|');
    feed(encoding.name);
    feed('|');
    feed(sourcePath ?? '');
    return 'dc_${hash.toRadixString(16).padLeft(16, '0')}';
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'type': type.name,
        'value': value,
        'encoding': encoding.name,
        if (sourcePath != null) 'sourcePath': sourcePath,
        'sourceSnippet': sourceSnippet,
      };

  @override
  String toString() =>
      'DerivedNetworkClue(${type.name}, $value, ${encoding.name})';
}

/// 有界的 URL / 域名去混淆器。
///
/// 每次扫描创建一个实例，在同一遍字符串遍历里调用 [collect]；预算与去重
/// 状态跟着实例走，不放在静态字段里（并发分析互不干扰）。
class NetworkDeobfuscator {
  /// 候选总上限。
  final int maxClues;

  /// 解码尝试上限，防止对抗样本用海量「像编码」的串拖垮扫描。
  final int maxAttempts;

  final List<DerivedNetworkClue> _clues = [];
  final Set<String> _seen = {};
  int _attempts = 0;
  bool _truncated = false;

  NetworkDeobfuscator({
    this.maxClues = defaultMaxClues,
    this.maxAttempts = defaultMaxAttempts,
  });

  static const int defaultMaxClues = 60;
  static const int defaultMaxAttempts = 20000;

  /// 原串短于这个长度不可能编码出一个像样的 URL/域名。
  static const int minSourceLength = 12;

  /// 原串长于这个长度基本是 base64/blob，解码开销与误报都不值得。
  static const int maxSourceLength = 4096;

  /// 解码结果的最大长度。
  static const int maxDecodedLength = 1024;

  /// 单条原串最多产出多少条候选。
  static const int maxCluesPerSource = 4;

  /// 原串片段保留长度。
  static const int maxSnippetLength = 120;

  List<DerivedNetworkClue> get clues => List.unmodifiable(_clues);

  /// 是否因预算截断（「没解完」≠「没有」）。
  bool get truncated => _truncated;

  /// 实际尝试解码的次数。
  int get attempts => _attempts;

  /// 收集一条字符串里的去混淆候选。
  void collect(String value, {String? sourcePath}) {
    if (_clues.length >= maxClues) {
      _truncated = true;
      return;
    }
    final length = value.length;
    if (length < minSourceLength || length > maxSourceLength) return;
    // 明文 URL 已由 `NetworkEndpoints` 收录；含 `://` 的串也不可能是
    // base64 / hex / 反转的编码结果，直接跳过。
    if (value.contains('://')) return;

    // 反转的 URL：`moc.elpmaxe//:sptth`。
    if (value.contains('//:')) {
      _attempt(
        value,
        NetworkDecodeEncoding.reversed,
        sourcePath,
        () => _reverse(value),
      );
      return;
    }
    // 反转的裸域名：`moc.elpmaxe`。只看首段是否反转后的 TLD。
    if (_looksReversedHost(value)) {
      _attempt(
        value,
        NetworkDecodeEncoding.reversed,
        sourcePath,
        () => _reverse(value),
      );
      return;
    }

    // 十六进制优先：hex 字符集是 base64 字符集的子集。
    if (_isHex(value)) {
      _attempt(
        value,
        NetworkDecodeEncoding.hex,
        sourcePath,
        () => _decodeHex(value),
      );
      return;
    }
    if (_isBase64(value, urlSafe: false)) {
      _attempt(
        value,
        NetworkDecodeEncoding.base64,
        sourcePath,
        () => _decodeBase64(value, urlSafe: false),
      );
      return;
    }
    if (_isBase64(value, urlSafe: true)) {
      _attempt(
        value,
        NetworkDecodeEncoding.base64Url,
        sourcePath,
        () => _decodeBase64(value, urlSafe: true),
      );
    }
  }

  void _attempt(
    String source,
    NetworkDecodeEncoding encoding,
    String? sourcePath,
    String? Function() decode,
  ) {
    if (_attempts >= maxAttempts) {
      _truncated = true;
      return;
    }
    _attempts++;
    final String? decoded;
    try {
      decoded = decode();
    } on FormatException {
      return;
    }
    if (decoded == null) return;
    final trimmed = decoded.trim();
    if (!_isPrintableAscii(trimmed)) return;
    if (!_looksLikeUrlOrHost(trimmed)) return;

    final domains = <String>{};
    final ips = <String>{};
    final clues = <NetworkClue>[];
    NetworkEndpoints.collect(
      trimmed,
      domains,
      ips,
      clues: clues,
      sourcePath: sourcePath,
    );
    if (clues.isEmpty) return;
    // 解码出完整 URL 时不再重复收它拆出来的域名；否则保留域名 / IPv4。
    final hasUrl = clues.any((c) =>
        c.type == NetworkClueType.url || c.type == NetworkClueType.websocket);
    final snippet = source.length > maxSnippetLength
        ? source.substring(0, maxSnippetLength)
        : source;
    var added = 0;
    for (final clue in clues) {
      if (_clues.length >= maxClues) {
        _truncated = true;
        break;
      }
      final keep = hasUrl
          ? (clue.type == NetworkClueType.url ||
              clue.type == NetworkClueType.websocket)
          : (clue.type == NetworkClueType.domain ||
              clue.type == NetworkClueType.ipv4);
      if (!keep) continue;
      final id = DerivedNetworkClue.createId(
        type: clue.type,
        value: clue.value,
        encoding: encoding,
        sourcePath: sourcePath,
      );
      if (!_seen.add(id)) continue;
      _clues.add(DerivedNetworkClue(
        id: id,
        type: clue.type,
        value: clue.value,
        encoding: encoding,
        sourceSnippet: snippet,
        sourcePath: sourcePath,
      ));
      added++;
      if (added >= maxCluesPerSource) break;
    }
  }

  // ---- 字符集判定 ----

  static bool _isHex(String value) {
    if (value.length < 16 || value.length.isOdd) return false;
    for (final unit in value.codeUnits) {
      final isDigit = unit >= 0x30 && unit <= 0x39;
      final isUpper = unit >= 0x41 && unit <= 0x46;
      final isLower = unit >= 0x61 && unit <= 0x66;
      if (!isDigit && !isUpper && !isLower) return false;
    }
    return true;
  }

  static bool _isBase64(String value, {required bool urlSafe}) {
    if (value.length < minSourceLength) return false;
    var padding = 0;
    for (var i = 0; i < value.length; i++) {
      final unit = value.codeUnitAt(i);
      if (unit == 0x3D) {
        // '=' 只能出现在末尾，且最多两个。
        padding++;
        if (padding > 2) return false;
        continue;
      }
      if (padding > 0) return false;
      if (_base64Value(unit, urlSafe) < 0) return false;
    }
    // 结构预筛：base64 编码的 ASCII URL，前 4 个字符解出的前 3 个字节
    // 必然是可打印 ASCII。普通标识符（`getApplicationContext` 这类全字母
    // 串）第一块解出来通常是控制字符 / 高位字节，直接挡掉，省得把解码
    // 尝试预算耗在方法名上。
    final v0 = _base64Value(value.codeUnitAt(0), urlSafe);
    final v1 = _base64Value(value.codeUnitAt(1), urlSafe);
    final v2 = _base64Value(value.codeUnitAt(2), urlSafe);
    final v3 = _base64Value(value.codeUnitAt(3), urlSafe);
    final b0 = (v0 << 2) | (v1 >> 4);
    final b1 = ((v1 & 0x0F) << 4) | (v2 >> 2);
    final b2 = ((v2 & 0x03) << 6) | v3;
    return _isPrintableUnit(b0) && _isPrintableUnit(b1) && _isPrintableUnit(b2);
  }

  static int _base64Value(int unit, bool urlSafe) {
    if (unit >= 0x41 && unit <= 0x5A) return unit - 0x41;
    if (unit >= 0x61 && unit <= 0x7A) return unit - 0x61 + 26;
    if (unit >= 0x30 && unit <= 0x39) return unit - 0x30 + 52;
    if (urlSafe) {
      if (unit == 0x2D) return 62; // -
      if (unit == 0x5F) return 63; // _
    } else {
      if (unit == 0x2B) return 62; // +
      if (unit == 0x2F) return 63; // /
    }
    return -1;
  }

  static bool _isPrintableUnit(int unit) => unit >= 0x20 && unit <= 0x7E;

  static const Set<String> _reversedTlds = {
    // 与 `NetworkEndpoints.tlds` 对应（逐字符反转）。
    'moc', 'nc', 'ten', 'gro', 'oi', 'oc', 'ia', 'ved', 'ppa', //
    'ofni', 'em', 'vt', 'zyx', 'pot', 'duolc', 'vog', 'ude',
  };

  static bool _looksReversedHost(String value) {
    // 反转后端口会跑到最前面（`0808:moc.elpmaxe`），先跳过 `端口:`。
    var hostPart = value;
    final colon = value.indexOf(':');
    if (colon > 0 && colon <= 5) {
      hostPart = value.substring(colon + 1);
    }
    final dot = hostPart.indexOf('.');
    if (dot <= 0) return false;
    return _reversedTlds.contains(hostPart.substring(0, dot).toLowerCase());
  }

  // ---- 解码 ----

  static String _reverse(String value) =>
      String.fromCharCodes(value.codeUnits.reversed);

  static String? _decodeBase64(String value, {required bool urlSafe}) {
    var normalized = value.replaceAll('=', '');
    final remainder = normalized.length % 4;
    if (remainder == 1) return null;
    if (remainder > 0) {
      normalized = normalized + '=' * (4 - remainder);
    }
    final bytes =
        urlSafe ? base64Url.decode(normalized) : base64.decode(normalized);
    return utf8.decode(bytes, allowMalformed: false);
  }

  static String? _decodeHex(String value) {
    final out = Uint8List(value.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      final hi = _hexValue(value.codeUnitAt(i * 2));
      final lo = _hexValue(value.codeUnitAt(i * 2 + 1));
      if (hi < 0 || lo < 0) return null;
      out[i] = (hi << 4) | lo;
    }
    return utf8.decode(out, allowMalformed: false);
  }

  static int _hexValue(int unit) {
    if (unit >= 0x30 && unit <= 0x39) return unit - 0x30;
    if (unit >= 0x41 && unit <= 0x46) return unit - 0x41 + 10;
    if (unit >= 0x61 && unit <= 0x66) return unit - 0x61 + 10;
    return -1;
  }

  // ---- 解码结果验收 ----

  static final RegExp _schemePattern = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://');

  static final RegExp _hostPattern = RegExp(
    r'^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?'
    r'(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+'
    r'(?::\d{1,5})?$',
  );

  static bool _looksLikeUrlOrHost(String value) =>
      _schemePattern.hasMatch(value) || _hostPattern.hasMatch(value);

  static bool _isPrintableAscii(String value) {
    if (value.isEmpty || value.length > maxDecodedLength) return false;
    for (final unit in value.codeUnits) {
      if (unit < 0x20 || unit > 0x7E) return false;
    }
    return true;
  }
}
