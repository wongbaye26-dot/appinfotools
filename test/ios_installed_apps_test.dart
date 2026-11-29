import 'package:apk_info_tool/utils/ios_install_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('解析两种分隔符并跳过表头', () {
    final apps = parseInstalledApps('''
Total: 3 apps
CFBundleIdentifier, CFBundleVersion
com.example.b, 2.0.1
com.apple.Preferences - 1.0
com.example.a, 1.2.3
''');
    expect(apps.map((a) => a.bundleId).toList(),
        ['com.apple.Preferences', 'com.example.a', 'com.example.b']);
    expect(apps.last.version, '2.0.1');
    expect(apps.first.version, '1.0');
  });

  test('没有版本时是 null，不写空串', () {
    final apps = parseInstalledApps('com.example.noversion\n');
    expect(apps.single.version, isNull);
  });

  test('不像 bundle id 的行全部跳过，不把警告当应用', () {
    final apps = parseInstalledApps('''
WARNING: could not connect
com.example.real, 3.0
''');
    expect(apps.single.bundleId, 'com.example.real');
  });
}
