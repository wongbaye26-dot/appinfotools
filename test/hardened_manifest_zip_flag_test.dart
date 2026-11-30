import 'dart:io';
import 'dart:typed_data';

import 'package:apk_parser/apk_parser.dart';
import 'package:flutter_test/flutter_test.dart';

/// 真实样本（jczb）的形态：AndroidManifest.xml 的**本地文件头**把加密位
/// 置 1，中央目录里却没有。`archive` 按本地头走「解密」分支，跳过 12 字节
/// 再 XOR，解出来必然不是 deflate —— 曾经让整包解析失败。
void main() {
  test('本地头加密位被伪造时仍能读出清单', () async {
    final fixture = File('test/fixtures/apk/signed-v2-v3.apk');
    final bytes = Uint8List.fromList(fixture.readAsBytesSync());

    final nameBytes = 'AndroidManifest.xml'.codeUnits;
    final patched = Uint8List.fromList(bytes);
    var found = false;
    for (var i = 0; i + 30 < patched.length - 4; i++) {
      if (patched[i] != 0x50 ||
          patched[i + 1] != 0x4b ||
          patched[i + 2] != 0x03 ||
          patched[i + 3] != 0x04) {
        continue;
      }
      final nameLen = ByteData.sublistView(patched, i + 26, i + 28)
          .getUint16(0, Endian.little);
      if (nameLen != nameBytes.length) continue;
      var same = true;
      for (var k = 0; k < nameLen; k++) {
        if (patched[i + 30 + k] != nameBytes[k]) {
          same = false;
          break;
        }
      }
      if (!same) continue;
      // 只改本地头的 flag，数据区不动 —— 与加固包的做法一致。
      final flags = ByteData.sublistView(patched, i + 6, i + 8)
          .getUint16(0, Endian.little);
      ByteData.sublistView(patched, i + 6, i + 8)
          .setUint16(0, flags | 0x1, Endian.little);
      found = true;
      break;
    }
    expect(found, isTrue, reason: '夹具里应当有 AndroidManifest.xml 的本地头');

    final dir = Directory.systemTemp.createTempSync('ait-zipflag-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/patched.apk')..writeAsBytesSync(patched);

    final reader = ApkReader();
    expect(await reader.open(file.path), ArchiveOpenResult.ok);
    final meta = await reader.parse();
    expect(meta, isNotNull, reason: '伪造的加密位不该让整包无法解析');
    expect(meta!.packageName, isNotEmpty);
    expect(reader.manifestFailure, isNull);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
