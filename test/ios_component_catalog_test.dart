import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/ipaparser/ipa_analysis.dart';
import 'package:apk_info_tool/utils/ios_component_catalog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ipa_parser/ipa_parser.dart' show IosBundleKind;

IosNestedBinary _binary(
  String bundlePath, {
  String? identifier,
  String? version,
}) =>
    IosNestedBinary(
      bundlePath: bundlePath,
      kind: IosBundleKind.framework,
      path: '$bundlePath/$bundlePath',
      bundleIdentifier: identifier,
      shortVersion: version,
    );

void main() {
  test('有 identifier + 版本时置信度为 high，purl 带 ios 平台', () {
    final components = IosComponentCatalog.fromNestedBinaries([
      _binary('Frameworks/Alamofire.framework',
          identifier: 'org.alamofire.Alamofire', version: '5.9.1'),
    ]);
    final component = components.single;
    expect(component.name, 'org.alamofire.Alamofire');
    expect(component.version, '5.9.1');
    expect(component.platform, ComponentPlatform.ios);
    expect(component.identification,
        ComponentIdentificationMethod.frameworkBundle);
    expect(component.confidence, ComponentConfidence.high);
    expect(component.purl, contains('platform=ios'));
  });

  test('只有目录名时退回 medium，且不编造版本', () {
    final components = IosComponentCatalog.fromNestedBinaries([
      _binary('Frameworks/Mystery.framework'),
    ]);
    final component = components.single;
    expect(component.name, 'Mystery.framework');
    expect(component.version, isNull);
    expect(component.confidence, ComponentConfidence.medium);
  });

  test('同名组件去重；空输入返回空列表', () {
    expect(IosComponentCatalog.fromNestedBinaries(null), isEmpty);
    expect(IosComponentCatalog.fromNestedBinaries(const []), isEmpty);
    final components = IosComponentCatalog.fromNestedBinaries([
      _binary('A.framework', identifier: 'com.example.a'),
      _binary('B.framework', identifier: 'com.example.a'),
    ]);
    expect(components, hasLength(1));
  });
}
