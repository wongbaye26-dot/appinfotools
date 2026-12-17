import 'dart:convert';
import 'dart:io';

import 'package:app_analysis/app_analysis.dart';
import 'package:archive/archive.dart';
import 'package:test/test.dart';

const _plist = '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDisplayName</key><string>Demo App</string>
  <key>CFBundleIdentifier</key><string>com.example.demo</string>
  <key>CFBundleShortVersionString</key><string>1.2.3</string>
  <key>CFBundleVersion</key><string>45</string>
  <key>CFBundleExecutable</key><string>Demo</string>
  <key>MinimumOSVersion</key><string>15.0</string>
  <key>CFBundleURLTypes</key>
  <array><dict><key>CFBundleURLSchemes</key>
    <array><string>demo</string></array></dict></array>
  <key>NSPhotoLibraryUsageDescription</key><string>Pick a photo</string>
</dict>
</plist>
''';

File _makeIpa(Directory dir, {bool withProvision = false}) {
  final archive = Archive()
    ..add(
      ArchiveFile(
        'Payload/Demo.app/Info.plist',
        utf8.encode(_plist).length,
        utf8.encode(_plist),
      ),
    )
    ..add(ArchiveFile.bytes('Payload/Demo.app/Demo', [0xCF, 0xFA, 0xED, 0xFE]))
    ..add(
      ArchiveFile.bytes(
        'Payload/Demo.app/_CodeSignature/CodeResources',
        utf8.encode('resources'),
      ),
    );
  if (withProvision) {
    final provision = File(
      '../../test/fixtures/ipa/embedded.mobileprovision',
    ).readAsBytesSync();
    archive.add(
      ArchiveFile.bytes('Payload/Demo.app/embedded.mobileprovision', provision),
    );
  }
  final file = File('${dir.path}/demo.ipa')
    ..writeAsBytesSync(ZipEncoder().encode(archive));
  return file;
}

void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('ipa-cli');
  });

  tearDown(() {
    dir.deleteSync(recursive: true);
  });

  test('.ipa 输出 iOS 静态事实', () async {
    final outcome = await HeadlessAnalyzer.analyze(_makeIpa(dir).path);
    final json = outcome!.json;
    expect(json['platform'], 'ios');
    final package = json['package'] as Map;
    expect(package['name'], 'com.example.demo');
    expect(package['label'], 'Demo App');
    expect(package['versionName'], '1.2.3');
    expect(package['buildNumber'], '45');
    expect(package['minimumOS'], '15.0');
    expect(json['urlSchemes'], ['demo']);
    expect(
      (json['privacyUsageDescriptions']
          as Map)['NSPhotoLibraryUsageDescription'],
      'Pick a photo',
    );
    expect((json['signature'] as Map)['hasEmbeddedProvision'], isFalse);
    // iOS 安全审计已接入 CLI：与 Android 同一形状（findings / coverage 列表）。
    final security = json['security'] as Map;
    expect(security['engineVersion'], isA<String>());
    expect(security['rulesVersion'], isA<String>());
    expect(security['findings'], isA<List>());
    expect(security['coverage'], isA<List>());
    expect(security['limitations'], isA<List>());
    expect(jsonEncode(json), isA<String>());
  });

  test('.ipa 的安全发现能进入 AI 证据包（不再恒为 no_evidence）', () async {
    final outcome = await HeadlessAnalyzer.analyze(_makeIpa(dir).path);
    final json = outcome!.json;
    final findings = (json['security'] as Map)['findings'] as List;
    expect(findings, isNotEmpty, reason: '最小夹具也应产出至少一条 iOS 发现');
    final evidence = AiCli.buildEvidence(json);
    final ids = evidence.items.map((item) => item.id).toList();
    expect(ids, contains('ev_cli_finding_1'));
    expect(evidence.sufficiency.canAnalyze, isTrue);
    expect(evidence.platform, 'ios');
    expect(evidence.artifactId, isNotEmpty);
  });

  test('带描述文件的 IPA 能读出证书链（不宣称验证）', () async {
    final outcome = await HeadlessAnalyzer.analyze(
      _makeIpa(dir, withProvision: true).path,
    );
    final signature = outcome!.json['signature'] as Map;
    expect(signature['hasEmbeddedProvision'], isTrue);
    expect(signature['certificates'], isNotEmpty);
    final certificate = (signature['certificates'] as List).first as Map;
    expect(certificate['subject'], isNotNull);
  });
}
