import 'dart:typed_data';

import 'package:apk_info_tool/apkparser/apk_info.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _bytes(List<int> head, {int pad = 16}) =>
    Uint8List.fromList([...head, ...List.filled(pad, 0)]);

void main() {
  test('按 magic bytes 识别常见图片格式', () {
    expect(looksLikeImageBytes(_bytes([0x89, 0x50, 0x4E, 0x47])), isTrue);
    expect(looksLikeImageBytes(_bytes([0xFF, 0xD8, 0xFF, 0xE0])), isTrue);
    expect(looksLikeImageBytes(_bytes([0x47, 0x49, 0x46, 0x38, 0x39])), isTrue);
    expect(
      looksLikeImageBytes(_bytes([
        0x52, 0x49, 0x46, 0x46, 0x10, 0x00, 0x00, 0x00, //
        0x57, 0x45, 0x42, 0x50,
      ])),
      isTrue,
    );
  });

  test('非图片字节与过短内容返回 false', () {
    expect(looksLikeImageBytes(_bytes([0x3C, 0x3F, 0x78, 0x6D])), isFalse);
    expect(looksLikeImageBytes(Uint8List.fromList([0x89, 0x50])), isFalse);
    expect(looksLikeImageBytes(Uint8List(0)), isFalse);
  });
}
