// 加固包伪造加密位 + 本地头 extra 字段奇数长度时的解码回归测试。
//
// 真实样本 `dysq.apk`（840 条目）中大量条目带 `0x1` 加密位，且本地头
// extra 字段是 REAP 记录（id 0x1ea1）+ 奇数长度的数据（总长 41/43 字节）。
// `archive 4.0.9` fork 的 `ZipFile.read` 在解析加密条目的 extra 字段时用
// `while (!extra.isEOS)` 每次读 2 字节，遇到奇数长度会在最后 1 字节上抛
// `RangeError`，导致 `ApkReader.open` 把整个包判成 `archive is corrupt`。
// `archive 4.7.1` 已修复该循环（要求剩余 >= 4 字节才读子字段头）。
//
// 这里手工构造一个 123 字节的最小 ZIP（flag 0x1、STORE、extra 5 字节），
// 钉住「解码器不再因奇数 extra 崩溃」—— 降级回旧版本时这条会立刻失败。
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:test/test.dart';

Uint8List _zipWithOddExtra() {
  final name = ascii.encode('a.txt');
  final data = ascii.encode('hello');
  final crc = getCrc32(data);
  final extra = Uint8List.fromList([0x1e, 0xa1, 0x01, 0x00, 0x00]);

  void u16(BytesBuilder b, int v) => b.add([v & 0xff, (v >> 8) & 0xff]);
  void u32(BytesBuilder b, int v) => b.add([
        v & 0xff,
        (v >> 8) & 0xff,
        (v >> 16) & 0xff,
        (v >> 24) & 0xff,
      ]);

  final local = BytesBuilder();
  u32(local, 0x04034b50); // local file header
  u16(local, 20); // version needed
  u16(local, 0x1); // flags: 伪造加密位
  u16(local, 0); // method: STORE
  u16(local, 0); // time
  u16(local, 0); // date
  u32(local, crc);
  u32(local, data.length);
  u32(local, data.length);
  u16(local, name.length);
  u16(local, extra.length);
  local
    ..add(name)
    ..add(extra)
    ..add(data);

  final central = BytesBuilder();
  u32(central, 0x02014b50); // central directory header
  u16(central, 20); // version made by
  u16(central, 20); // version needed
  u16(central, 0x1); // flags
  u16(central, 0); // method
  u16(central, 0); // time
  u16(central, 0); // date
  u32(central, crc);
  u32(central, data.length);
  u32(central, data.length);
  u16(central, name.length);
  u16(central, extra.length);
  u16(central, 0); // comment length
  u16(central, 0); // disk number start
  u16(central, 0); // internal attributes
  u32(central, 0); // external attributes
  u32(central, 0); // local header offset
  central
    ..add(name)
    ..add(extra);

  final localBytes = local.toBytes();
  final centralBytes = central.toBytes();
  final eocd = BytesBuilder();
  u32(eocd, 0x06054b50); // end of central directory
  u16(eocd, 0);
  u16(eocd, 0);
  u16(eocd, 1);
  u16(eocd, 1);
  u32(eocd, centralBytes.length);
  u32(eocd, localBytes.length);
  u16(eocd, 0);

  return Uint8List.fromList(
    localBytes + centralBytes + eocd.toBytes(),
  );
}

void main() {
  test('伪造加密位 + 奇数长度 extra 字段仍能解码，不再抛 RangeError', () {
    final archive = ZipDecoder().decodeBytes(_zipWithOddExtra());

    expect(archive.files, hasLength(1));
    final file = archive.files.first;
    expect(file.name, 'a.txt');
    expect(file.size, 5);

    final raw = file.rawContent as ZipFile;
    expect(raw.flags & 0x1, 0x1, reason: '加密位被伪造但解码器不应崩溃');
    expect(raw.compressedSize, 5);
  });
}
