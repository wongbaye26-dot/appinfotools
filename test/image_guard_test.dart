import 'dart:typed_data';

import 'package:apk_info_tool/utils/image_guard.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _png(int width, int height) {
  final data = Uint8List(33);
  data.setAll(0, [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  // 长度 + IHDR 之后就是宽高（大端）。
  data[12] = 0x49; // I
  data[13] = 0x48; // H
  data[14] = 0x44; // D
  data[15] = 0x52; // R
  final w = width;
  final h = height;
  data[16] = (w >> 24) & 0xFF;
  data[17] = (w >> 16) & 0xFF;
  data[18] = (w >> 8) & 0xFF;
  data[19] = w & 0xFF;
  data[20] = (h >> 24) & 0xFF;
  data[21] = (h >> 16) & 0xFF;
  data[22] = (h >> 8) & 0xFF;
  data[23] = h & 0xFF;
  return data;
}

Uint8List _webpVp8x(int width, int height) {
  final data = Uint8List(40);
  data.setAll(0, 'RIFF'.codeUnits);
  data.setAll(8, 'WEBP'.codeUnits);
  data.setAll(12, 'VP8X'.codeUnits);
  final w = width - 1;
  final h = height - 1;
  data[24] = w & 0xFF;
  data[25] = (w >> 8) & 0xFF;
  data[26] = (w >> 16) & 0xFF;
  data[27] = h & 0xFF;
  data[28] = (h >> 8) & 0xFF;
  data[29] = (h >> 16) & 0xFF;
  return data;
}

void main() {
  test('正常尺寸的 PNG 放行', () {
    expect(ImageGuard.isSafe(_png(192, 192)), isTrue);
    expect(ImageGuard.readSize(_png(192, 192)), (192, 192));
  });

  test('超长边或超像素的 PNG 被拒', () {
    expect(ImageGuard.isSafe(_png(5000, 32)), isFalse);
    // 4000 x 4000 = 1600 万像素，正好在上限内；4096 x 4096 超出像素上限。
    expect(ImageGuard.isSafe(_png(4000, 4000)), isTrue);
    expect(ImageGuard.isSafe(_png(4096, 4096)), isFalse);
  });

  test('WebP VP8X 的 24 位宽高按 +1 读取', () {
    expect(ImageGuard.readSize(_webpVp8x(1024, 512)), (1024, 512));
    expect(ImageGuard.isSafe(_webpVp8x(9000, 512)), isFalse);
  });

  test('读不出尺寸时按体积兜底：超过 8 MiB 拒绝', () {
    final junk = Uint8List(9 * 1024 * 1024)..setAll(0, [1, 2, 3, 4]);
    expect(ImageGuard.isSafe(junk), isFalse);
    final smallJunk = Uint8List(1024);
    expect(ImageGuard.isSafe(smallJunk), isTrue);
  });

  test('宽或高为 0 视为不可解码', () {
    expect(ImageGuard.isSafe(_png(0, 100)), isFalse);
  });
}
