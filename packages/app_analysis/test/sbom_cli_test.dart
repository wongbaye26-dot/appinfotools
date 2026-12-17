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

  test('有漏洞命中时 CycloneDX 带上 vulnerabilities', () {
    final json = <String, dynamic>{
      'application': {
        'appName': 'demo',
        'version': '1.0',
        'packageId': 'com.example.demo',
      },
      'libraries': {'native': [], 'components': [], 'dex': []},
      'vulnerabilities': {
        'database': {'source': 'osv', 'entries': 1},
        'componentCount': 1,
        'hits': [
          {
            'id': 'GHSA-1',
            'summary': 'proto pollution',
            'severity': 'high',
            'cvssVector': 'CVSS:3.1/AV:N',
            'purl': 'pkg:npm/lodash',
            'version': '4.17.20',
            'coordinate': 'lodash@4.17.20',
            'ecosystem': 'npm',
            'aliases': ['CVE-2020-8203'],
          },
        ],
      },
    };
    final bom = jsonDecode(CliSbom.cyclonedx(json)) as Map<String, dynamic>;
    final vulns = bom['vulnerabilities'] as List;
    expect((vulns.single as Map)['id'], 'GHSA-1');
    expect(
      ((vulns.single as Map)['affects'] as List).single['ref'],
      'pkg:npm/lodash@4.17.20',
    );
  });

  test('包内清单组件带许可证进入 CycloneDX 与 SPDX', () {
    final json = <String, dynamic>{
      ..._json(),
      'packages': [
        {
          'id': 'cmp_sdk',
          'name': 'sdk',
          'version': '1.2.3',
          'ecosystem': 'maven',
          'platform': 'android',
          'purl': 'pkg:maven/com.example/sdk@1.2.3?platform=android',
          'licenses': ['Apache-2.0'],
        },
      ],
    };
    final bom = jsonDecode(CliSbom.cyclonedx(json)) as Map;
    final components = (bom['components'] as List).cast<Map>();
    final sdk = components.firstWhere((c) => c['name'] == 'sdk');
    expect(sdk['version'], '1.2.3');
    expect(sdk['licenses'], [
      {
        'license': {'name': 'Apache-2.0'},
      },
    ]);
    expect(sdk['properties'], isNotEmpty);

    final spdx = jsonDecode(CliSbom.spdx(json)) as Map;
    final packages = (spdx['packages'] as List).cast<Map>();
    final sdkPackage = packages.firstWhere((p) => p['name'] == 'sdk');
    expect(sdkPackage['licenseDeclared'], 'Apache-2.0');
    expect(sdkPackage['licenseConcluded'], 'NOASSERTION');
    expect(sdkPackage['versionInfo'], '1.2.3');
  });
}
