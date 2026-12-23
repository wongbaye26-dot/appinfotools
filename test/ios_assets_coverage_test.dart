// `ios.assets` 覆盖维度：`Assets.car` 有没有读出来，必须如实说。
//
// 评审里点名的缺口：「iOS 连一个 Assets.car 解析成功与否的覆盖项都没有 ——
// 图标解析失败时，用户看不到『这一维我们没读出来』」。
//
// 六种状态要分开，不能混：
// - 没传图标解析结果 → notScanned（审计没拿到这份数据）
// - 索引解析成功 → covered（covered/limit = rendition 数）
// - 读到了但索引解析失败 → notCovered（带原因）
// - 声明了但缺失 / 读不出 → notCovered
// - 包里有但没被 CFBundleIconName 引用 → notCovered（存在且没解析）
// - 包里没有 → notApplicable（不算缺口）

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:analysis_model/analysis_model.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ipa_parser/ipa_parser.dart';

const _bundlePath = 'Payload/Example.app';

/// 真实 `Assets.car` 夹具（macOS 自带，18 KB、4 张图）。
const _carFixture = 'test/fixtures/car/installer-progress.car';

IosBundle _bundle() => const IosBundle(
      kind: IosBundleKind.mainApp,
      path: _bundlePath,
      name: 'Example.app',
      infoPlistPath: '$_bundlePath/Info.plist',
      infoPlistSize: 512,
      fileCount: 3,
      uncompressedBytes: 4096,
    );

Archive _archive({required String infoPlist, Uint8List? car}) {
  final archive = Archive();
  final plistBytes = const Utf8Encoder().convert(infoPlist);
  archive.addFile(
      ArchiveFile('$_bundlePath/Info.plist', plistBytes.length, plistBytes));
  if (car != null) {
    archive.addFile(ArchiveFile('$_bundlePath/Assets.car', car.length, car));
  }
  return archive;
}

const _plistWithIconName = '''
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.example.carfixture</string>
  <key>CFBundleIcons</key>
  <dict>
    <key>CFBundlePrimaryIcon</key>
    <dict>
      <key>CFBundleIconName</key><string>AppIcon</string>
    </dict>
  </dict>
</dict></plist>
''';

const _plistWithoutIconName = '''
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.example.carfixture</string>
</dict></plist>
''';

CoverageEntry _assets(SecurityAnalysisResult r) =>
    r.coverage.entry('ios.assets')!;

void main() {
  group('ios.assets 覆盖维度', () {
    test('未传图标解析结果时标 notScanned，不假装已覆盖或不适用', () {
      final archive = _archive(infoPlist: _plistWithoutIconName);
      final result = IosPrivacyAudit.audit(
        infoPlist: IpaInfoPlistReader.read(archive, _bundle()),
      );
      final entry = _assets(result);
      expect(entry.status, CoverageStatus.notScanned);
      expect(entry.noteCode, 'ios.assets.not_scanned');
      expect(entry.isGap, isTrue);
    });

    test('真实 Assets.car 解析成功：covered，比例与 rendition 数一致', () {
      final car = File(_carFixture).readAsBytesSync();
      final archive = _archive(infoPlist: _plistWithIconName, car: car);
      final plist = IpaInfoPlistReader.read(archive, _bundle());
      final icon = IpaIconResolver.resolve(archive, plist);
      expect(icon.assetCatalogPresent, isTrue);
      expect(icon.assetCatalogDeclared, isTrue);
      expect(icon.assetCatalog!.parsed, isTrue);

      final entry = _assets(IosPrivacyAudit.audit(
        infoPlist: plist,
        iconResolution: icon,
      ));
      expect(entry.status, CoverageStatus.covered);
      expect(entry.covered, icon.assetCatalog!.images.length);
      expect(entry.limit, icon.assetCatalog!.images.length);
      expect(entry.noteCode, 'ios.assets.indexed');
      expect(entry.noteArgs['renditions'], icon.assetCatalog!.images.length);
      expect(entry.noteArgs['assets'], icon.assetCatalog!.assetNames.length);
      expect(entry.isGap, isFalse);
    });

    test('声明了 CFBundleIconName 但没有 Assets.car：notCovered + missing', () {
      final archive = _archive(infoPlist: _plistWithIconName);
      final plist = IpaInfoPlistReader.read(archive, _bundle());
      final icon = IpaIconResolver.resolve(archive, plist);
      expect(icon.assetCatalogPresent, isFalse);
      expect(icon.assetCatalogDeclared, isTrue);
      final entry = _assets(IosPrivacyAudit.audit(
        infoPlist: plist,
        iconResolution: icon,
      ));
      expect(entry.status, CoverageStatus.notCovered);
      expect(entry.noteCode, 'ios.assets.missing');
    });

    test('Assets.car 存在但坏了：notCovered + unparsed，带原因', () {
      final junk = Uint8List.fromList(List.filled(512, 0x41));
      final archive = _archive(infoPlist: _plistWithIconName, car: junk);
      final plist = IpaInfoPlistReader.read(archive, _bundle());
      final icon = IpaIconResolver.resolve(archive, plist);
      expect(icon.assetCatalogPresent, isTrue);
      expect(icon.assetCatalog, isNotNull);
      expect(icon.assetCatalog!.parsed, isFalse);
      final entry = _assets(IosPrivacyAudit.audit(
        infoPlist: plist,
        iconResolution: icon,
      ));
      expect(entry.status, CoverageStatus.notCovered);
      expect(entry.noteCode, 'ios.assets.unparsed');
      expect(entry.noteArgs['reason'], isNotEmpty);
    });

    test('包里有 Assets.car 但没声明 CFBundleIconName：notCovered + unreferenced', () {
      final car = File(_carFixture).readAsBytesSync();
      final archive = _archive(infoPlist: _plistWithoutIconName, car: car);
      final plist = IpaInfoPlistReader.read(archive, _bundle());
      final icon = IpaIconResolver.resolve(archive, plist);
      expect(icon.assetCatalogPresent, isTrue);
      expect(icon.assetCatalogDeclared, isFalse);
      expect(icon.assetCatalog, isNull,
          reason: '没有 CFBundleIconName 就不会去读资源目录');
      final entry = _assets(IosPrivacyAudit.audit(
        infoPlist: plist,
        iconResolution: icon,
      ));
      expect(entry.status, CoverageStatus.notCovered);
      expect(entry.noteCode, 'ios.assets.unreferenced');
    });

    test('包里没有 Assets.car：notApplicable，不算缺口', () {
      final archive = _archive(infoPlist: _plistWithoutIconName);
      final plist = IpaInfoPlistReader.read(archive, _bundle());
      final icon = IpaIconResolver.resolve(archive, plist);
      final entry = _assets(IosPrivacyAudit.audit(
        infoPlist: plist,
        iconResolution: icon,
      ));
      expect(entry.status, CoverageStatus.notApplicable);
      expect(entry.noteCode, 'ios.assets.absent');
      expect(entry.isGap, isFalse);
    });

    test('声明了 CFBundleIconName、Assets.car 存在但读不出来：unreadable', () {
      const icon = IosIconResolution(
        assetCatalogPresent: true,
        assetCatalogDeclared: true,
      );
      final archive = _archive(infoPlist: _plistWithIconName);
      final entry = _assets(IosPrivacyAudit.audit(
        infoPlist: IpaInfoPlistReader.read(archive, _bundle()),
        iconResolution: icon,
      ));
      expect(entry.status, CoverageStatus.notCovered);
      expect(entry.noteCode, 'ios.assets.unreadable');
    });
  });
}
