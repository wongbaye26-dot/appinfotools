import 'dart:convert';

import 'package:app_analysis/src/sbom_cli.dart';
import 'package:test/test.dart';

Map<String, dynamic> _json() => {
  'schema': 'appinfotool.cli.v1',
  'generatedAt': '2026-11-29T12:00:00.000Z',
  'file': {'sha256': 'aa' * 32},
  'package': {
    'name': 'com.example.demo',
    'label': 'Demo',
    'versionName': '1.2.3',
  },
  'libraries': {
    'native': [
      {'label': 'libflutter.so', 'ruleId': 1, 'count': 2},
    ],
    'components': [
      {'label': 'Firebase', 'ruleId': 7, 'count': 3},
    ],
    'dex': const [],
  },
};

void main() {
  test('CycloneDX 含应用与三类组件身份', () {
    final bom = jsonDecode(CliSbom.cyclonedx(_json())) as Map;
    expect(bom['bomFormat'], 'CycloneDX');
    expect(bom['specVersion'], '1.5');
    expect(bom['metadata']['component']['name'], 'Demo');
    final names = [for (final c in bom['components'] as List) c['name']];
    expect(names, ['libflutter.so', 'Firebase']);
    expect(
      bom['components'][0]['properties'][0]['name'],
      'appinfotool:matchKind',
    );
  });

  test('SPDX 结构完整且与 CycloneDX 组件数一致', () {
    final spdx = jsonDecode(CliSbom.spdx(_json())) as Map;
    expect(spdx['spdxVersion'], 'SPDX-2.3');
    expect(spdx['packages'], hasLength(3)); // 应用 + 2 组件
    expect(spdx['relationships'], hasLength(3));
  });

  test('没有库识别结果时组件为空，不编造其他生态', () {
    final empty = Map<String, dynamic>.from(_json())..remove('libraries');
    final bom = jsonDecode(CliSbom.cyclonedx(empty)) as Map;
    expect(bom['components'], isEmpty);
  });
}
