import 'dart:io';

import 'package:apk_info_tool/apkparser/apk_info.dart';
import 'package:flutter_test/flutter_test.dart';

/// 混淆资源名的 APK 必须仍能解出图标。
///
/// 样本涉及第三方应用，不能进仓库；设置 `OBFUSCATED_ICON_APK` 指向它即可运行。
void main() {
  final path = Platform.environment['OBFUSCATED_ICON_APK'];
  test('混淆资源名时图标仍可解析', () async {
    final info = await getApkInfo(path!);
    expect(info, isNotNull);
    expect(info!.mainIconImage, isNotNull, reason: '主图标应当解出来');
    expect(info.icons, isNotEmpty, reason: '应当至少有一个 DPI 候选');
  }, skip: path == null ? '未设置 OBFUSCATED_ICON_APK' : null);
}
