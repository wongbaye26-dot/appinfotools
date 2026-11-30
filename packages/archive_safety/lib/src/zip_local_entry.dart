import 'dart:io';
import 'dart:typed_data';

/// 在 ZIP 里按 **本地文件头** 读取一个条目的开头，绕开中央目录与加密标记。
///
/// 为什么需要它：加固包会把本地头的加密位（bit 0）置 1、中央目录里却不置，
/// 真正的数据仍是普通 deflate。`archive` 库只看本地头，于是走「解密」分支，
/// 跳过 12 字节伪加密头再 XOR，解出来必然不是合法 deflate —— 两个真实样本
/// （清单被零填充到 52 MB / 441 MB）都卡在这里。中央目录才是权威元数据，
/// 但 `archive` 的读取路径没有给我们中途改判的机会，所以这里自己扫本地头。
///
/// 安全约束：只认文件名精确匹配的条目；压缩字节上限 [maxCompressedBytes]、
/// 产出上限 [maxBytes]；任何结构异常返回 null，由调用方回退，不抛异常。
Uint8List? readLocalEntryPrefix(
  String archivePath,
  String entryName, {
  required int maxBytes,
  int maxCompressedBytes = 64 * 1024 * 1024,
}) =>
    readLocalEntrySlice(
      archivePath,
      entryName,
      maxBytes: maxBytes,
      maxCompressedBytes: maxCompressedBytes,
    );

/// 读一个条目**跳过前 [skipBytes] 字节**之后的一段。
///
/// 用于清单被“前导填充块”包住的加固样本：填充块声明几十到几百 MB
/// （实测 quye1：440 MB 全零块，真实 AXML 从 440 MB 处才开始），
/// 解压后丢弃前缀、只留后面真正的内容 —— 峰值内存 = 保留量，不是 440 MB。
Uint8List? readLocalEntrySlice(
  String archivePath,
  String entryName, {
  required int maxBytes,
  int maxCompressedBytes = 64 * 1024 * 1024,
  int skipBytes = 0,
}) {
  RandomAccessFile? raf;
  try {
    raf = File(archivePath).openSync();
    final length = raf.lengthSync();
    final nameBytes = Uint8List.fromList(entryName.codeUnits);
    const chunk = 1 << 20;
    var offset = 0;
    while (offset < length) {
      final size =
          (offset + chunk + 64 < length) ? chunk + 64 : length - offset;
      raf.setPositionSync(offset);
      final buf = raf.readSync(size);
      for (var i = 0; i + 30 < buf.length; i++) {
        if (buf[i] != 0x50 ||
            buf[i + 1] != 0x4b ||
            buf[i + 2] != 0x03 ||
            buf[i + 3] != 0x04) {
          continue;
        }
        final header = ByteData.sublistView(buf, i, i + 30);
        final method = header.getUint16(8, Endian.little);
        final compressed = header.getUint32(18, Endian.little);
        final nameLen = header.getUint16(26, Endian.little);
        final extraLen = header.getUint16(28, Endian.little);
        if (nameLen != nameBytes.length || i + 30 + nameLen > buf.length) {
          continue;
        }
        var match = true;
        for (var k = 0; k < nameLen; k++) {
          if (buf[i + 30 + k] != nameBytes[k]) {
            match = false;
            break;
          }
        }
        if (!match) continue;
        // bit 3（数据描述符）时有些打包器仍会写正确的 compressedSize；
        // 只有它真的为 0 才无法定位数据，交给中央目录路径处理。
        if (compressed == 0 || compressed > maxCompressedBytes) {
          return null;
        }
        if (method != 8 && method != 0) return null;
        final dataStart = offset + i + 30 + nameLen + extraLen;
        if (dataStart + compressed > length) return null;
        final raw = _readAt(raf, dataStart, compressed);
        if (method == 0) {
          if (skipBytes >= raw.length) return null;
          final end = skipBytes + maxBytes < raw.length
              ? skipBytes + maxBytes
              : raw.length;
          return Uint8List.sublistView(raw, skipBytes, end);
        }
        return _inflatePrefix(raw, maxBytes, skipBytes: skipBytes);
      }
      if (buf.length <= 30) break;
      offset += buf.length - 30;
    }
    return null;
  } catch (_) {
    return null;
  } finally {
    raf?.closeSync();
  }
}

Uint8List _readAt(RandomAccessFile raf, int position, int length) {
  raf.setPositionSync(position);
  final out = BytesBuilder(copy: false);
  var remaining = length;
  while (remaining > 0) {
    final part = raf.readSync(remaining > 1 << 20 ? 1 << 20 : remaining);
    if (part.isEmpty) break;
    out.add(part);
    remaining -= part.length;
  }
  return out.takeBytes();
}

Uint8List? _inflatePrefix(Uint8List compressed, int maxBytes,
    {int skipBytes = 0}) {
  final sink = _CappedSink(maxBytes, skipBytes: skipBytes);
  try {
    final decoder = ZLibCodec(raw: true).decoder.startChunkedConversion(sink);
    // 分块喂入：上限在超限那一刻生效，不会先把 52 MB 解到内存里。
    const block = 1 << 16;
    for (var i = 0; i < compressed.length; i += block) {
      final end =
          (i + block < compressed.length) ? i + block : compressed.length;
      decoder.add(Uint8List.sublistView(compressed, i, end));
    }
    decoder.close();
  } on _Capped {
    // 前缀已足够。
  } catch (_) {
    // 数据被截断/不是 deflate：有产出就用，没有就当不可读。
  }
  return sink.bytes.isEmpty ? null : Uint8List.fromList(sink.bytes);
}

class _Capped implements Exception {}

class _CappedSink implements Sink<List<int>> {
  _CappedSink(this.limit, {int skipBytes = 0}) : _skip = skipBytes;
  final int limit;
  int _skip;
  final List<int> bytes = <int>[];

  @override
  void add(List<int> data) {
    if (_skip > 0) {
      if (data.length <= _skip) {
        _skip -= data.length;
        return;
      }
      data = data.sublist(_skip);
      _skip = 0;
    }
    final room = limit - bytes.length;
    if (room <= 0) throw _Capped();
    if (data.length <= room) {
      bytes.addAll(data);
    } else {
      bytes.addAll(data.sublist(0, room));
      throw _Capped();
    }
  }

  @override
  void close() {}
}
