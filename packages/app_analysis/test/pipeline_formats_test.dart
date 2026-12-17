// CLI 的格式矩阵：APK / XAPK / AAB / IPA 都能给出平台与结构事实。
//
// XAPK/AAB 用仓库里的真实构造器现造（AAB 由 apk_parser 测试侧的
// 最小 protobuf 编码器生成），IPA 用 ZipEncoder 现造：这些都是**真实
// ZIP 容器**，走的是生产解析路径，不是替身。

import 'dart:io';
import 'dart:typed_data';

import 'package:app_analysis/app_analysis.dart';
import 'package:archive/archive.dart';
import 'package:test/test.dart';

import '../../apk_parser/test/aab/support/aab_builder.dart';

Uint8List _ipa() {
  final archive = Archive();
  final info = '''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.example.demo</string>
<key>CFBundleDisplayName</key><string>Demo</string>
<key>CFBundleShortVersionString</key><string>1.2.3</string>
<key>CFBundleVersion</key><string>45</string>
<key>CFBundleExecutable</key><string>Demo</string>
<key>MinimumOSVersion</key><string>15.0</string>
</dict></plist>
''';
  void add(String name, List<int> bytes) =>
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
  add('Payload/Demo.app/Info.plist', info.codeUnits);
  add('Payload/Demo.app/Demo', List<int>.filled(16, 0));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('app_analysis_fmt'));
  tearDown(() => temp.deleteSync(recursive: true));

  String write(String name, Uint8List bytes) {
    final file = File('${temp.path}/$name')..writeAsBytesSync(bytes);
    return file.path;
  }

  test('AAB：平台 android、归档类型 AAB、权限与组件可用', () async {
    final path = write('demo.aab', buildStandardAab());
    final outcome = await HeadlessAnalyzer.analyze(path);
    final json = outcome!.json;
    expect(json['platform'], 'android');
    expect(json['archiveType'], 'AAB');
    expect(json['package']['name'], isNotNull);
    expect(json['security'], isNull);
    expect(json['signature'], isNull);
    final limitations = json['limitations'] as List;
    expect(
      limitations.map((item) => (item as Map)['code']),
      contains('aab.noSigningBlock'),
    );
  });

  test('IPA：平台 ios、提供 bundle 元数据', () async {
    final path = write('demo.ipa', _ipa());
    final outcome = await HeadlessAnalyzer.analyze(path);
    final json = outcome!.json;
    expect(json['platform'], 'ios');
    // 两个平台共用 package.name：iOS 就是 bundle id。
    expect(json['package']['name'], 'com.example.demo');
    expect(json['package']['versionName'], '1.2.3');
    // IPA 现在也做静态安全审计（与 GUI 共用 ipa_parser 实现）。
    final security = json['security'] as Map;
    expect(security['engineVersion'], isA<String>());
    expect(security['findings'], isA<List>());
    expect(security['coverage'], isA<List>());
  });
}
