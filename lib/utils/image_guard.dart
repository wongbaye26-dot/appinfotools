import 'dart:typed_data';

/// 解码前的图片体检。
///
/// 为什么需要它：Flutter 的 `instantiateImageCodec` 在遇到病态图片（尺寸极大、
/// 头部与数据不符）时，崩溃发生在引擎/Skia 层，Dart 的 try/catch 接不住 ——
/// Windows 上表现为整个进程直接消失。能做的只有在**交给引擎之前**按文件头
/// 拒绝明显不合理的尺寸。
///
/// 判定原则：
/// - 只认能在文件头里读出宽高的格式（PNG / JPEG / GIF / WebP-VP8X）；
/// - 读不出来就放行（不能因为解析不了头部就拒绝所有图标）；
/// - 上限取 4096 x 4096 与 1600 万像素：启动器图标不会有这么大，
///   超过这个量级的"图标"九成是伪尺寸。
class ImageGuard {
  ImageGuard._();

  static const int maxSide = 4096;
  static const int maxPixels = 16 * 1000 * 1000;

  /// 尺寸是否可安全解码。读不出尺寸时返回 true。
  static bool isSafe(Uint8List data) {
    final size = readSize(data);
    if (size == null) return _smallEnough(data);
    if (size.$1 <= 0 || size.$2 <= 0) return false;
    if (size.$1 > maxSide || size.$2 > maxSide) return false;
    return size.$1 * size.$2 <= maxPixels;
  }

  /// 从文件头读取 (宽, 高)。不认识的格式返回 null。
  static (int, int)? readSize(Uint8List data) {
    if (data.length >= 24 &&
        data[0] == 0x89 &&
        data[1] == 0x50 &&
        data[2] == 0x4E &&
        data[3] == 0x47) {
      // PNG：IHDR 的宽高在 16..24，大端。
      final width = _u32be(data, 16);
      final height = _u32be(data, 20);
      return (width, height);
    }
    if (data.length >= 10 &&
        data[0] == 0x47 &&
        data[1] == 0x49 &&
        data[2] == 0x46) {
      // GIF：小端 16 位。
      final width = data[6] | (data[7] << 8);
      final height = data[8] | (data[9] << 8);
      return (width, height);
    }
    if (data.length >= 30 &&
        data[0] == 0x52 &&
        data[1] == 0x49 &&
        data[2] == 0x46 &&
        data[3] == 0x46 &&
        data[8] == 0x57 &&
        data[9] == 0x45 &&
        data[10] == 0x42 &&
        data[11] == 0x50) {
      // WebP：VP8X 有限宽高（24 位小端，存的是 宽-1 / 高-1）。
      if (data[12] == 0x56 &&
          data[13] == 0x50 &&
          data[14] == 0x38 &&
          data[15] == 0x58) {
        final width = (data[24] | (data[25] << 8) | (data[26] << 16)) + 1;
        final height = (data[27] | (data[28] << 8) | (data[29] << 16)) + 1;
        return (width, height);
      }
      return null;
    }
    if (data.length >= 4 && data[0] == 0xFF && data[1] == 0xD8) {
      return _jpegSize(data);
    }
    return null;
  }

  /// 解析 JPEG 的 SOF 段。找不到就返回 null。
  static (int, int)? _jpegSize(Uint8List data) {
    var offset = 2;
    while (offset + 9 < data.length) {
      if (data[offset] != 0xFF) {
        offset++;
        continue;
      }
      final marker = data[offset + 1];
      // SOF0..SOF3, SOF5..SOF7, SOF9..SOF11, SOF13..SOF15
      if ((marker >= 0xC0 &&
              marker <= 0xCF &&
              marker != 0xC4 &&
              marker != 0xC8 &&
              marker != 0xCC) ||
          marker == 0xC2) {
        final height = (data[offset + 5] << 8) | data[offset + 6];
        final width = (data[offset + 7] << 8) | data[offset + 8];
        return (width, height);
      }
      final length = (data[offset + 2] << 8) | data[offset + 3];
      if (length <= 0) return null;
      offset += 2 + length;
    }
    return null;
  }

  static int _u32be(Uint8List data, int offset) =>
      (data[offset] << 24) |
      (data[offset + 1] << 16) |
      (data[offset + 2] << 8) |
      data[offset + 3];

  /// 读不出尺寸时按体积兜底：超过 8 MiB 的"图标"不做解码。
  static bool _smallEnough(Uint8List data) => data.length <= 8 * 1024 * 1024;
}
