import 'package:apk_info_tool/models/analysis/analysis_run.dart';
import 'package:apk_info_tool/models/analysis/package_analysis_result.dart'
    show PackagePlatform;
import 'package:apk_info_tool/utils/run_comparison.dart';
import 'package:flutter_test/flutter_test.dart';

AnalysisRun _run({
  String id = 'r1',
  String packageName = 'com.example.demo',
  String version = '1.0.0',
  List<String> permissions = const ['android.permission.CAMERA'],
  List<Map<String, dynamic>> nativeGroups = const [],
  List<Map<String, dynamic>> findings = const [],
  Map<String, String> coverage = const {'manifest': 'full'},
  List<Map<String, dynamic>> artifacts = const [],
  Map<String, dynamic>? extra,
  int schema = 13,
  bool snapshot = true,
}) =>
    AnalysisRun(
      id: id,
      toolVersion: '2.11.1',
      platform: PackagePlatform.android,
      packagePath: '/tmp/$id.apk',
      startedAt: DateTime.utc(2026, 11, 28),
      status: AnalysisRunStatus.success,
      snapshot: snapshot
          ? {
              'reportSchemaVersion': schema,
              'application': {
                'packageName': packageName,
                'versionName': version,
                'permissions': permissions,
              },
              'inputArtifact': {'sha256': 'abc$id'},
              ...?extra,
              'security': {
                'evidence': [
                  {'id': 'ev1'},
                ],
                'artifacts': {'entries': artifacts},
              },
              'findings': findings,
              'coverage': {
                'entries': [
                  for (final entry in coverage.entries)
                    {'id': entry.key, 'status': entry.value},
                ],
              },
              'libraries': {
                'native': nativeGroups,
              },
            }
          : null,
    );

Map<String, dynamic> _finding(String ruleId, {String severity = 'p2'}) => {
      'ruleId': ruleId,
      'platform': 'android',
      'severity': severity,
      'evidence': [
        {'location': 'AndroidManifest.xml', 'locationCode': null},
      ],
    };

void main() {
  test('版本与权限变化被识别为 modified / added / removed', () {
    final left = _run(
      permissions: ['android.permission.CAMERA', 'android.permission.INTERNET'],
    );
    final right = _run(
      id: 'r2',
      version: '1.1.0',
      permissions: ['android.permission.CAMERA', 'android.permission.READ_SMS'],
    );
    final result = RunComparison.compare(left, right);
    expect(result.comparable, isTrue);
    expect(
      result.facts.firstWhere((e) => e.id == 'versionName').change,
      RunChangeKind.modified,
    );
    final permissionChanges = {
      for (final entry in result.permissions) entry.id: entry.change,
    };
    expect(permissionChanges['android.permission.INTERNET'],
        RunChangeKind.removed);
    expect(
        permissionChanges['android.permission.READ_SMS'], RunChangeKind.added);
  });

  test('发现项按指纹对齐：新增、严重程度变化', () {
    final left = _run(findings: [_finding('ANDROID-RULE-A')]);
    final right = _run(
      id: 'r2',
      findings: [
        _finding('ANDROID-RULE-A', severity: 'p1'),
        _finding('ANDROID-RULE-B'),
      ],
    );
    final result = RunComparison.compare(left, right);
    final byRule = {
      for (final entry in result.findings)
        (entry.label.isNotEmpty ? entry.label : entry.id): entry.change,
    };
    expect(byRule.values, contains(RunChangeKind.added));
    expect(result.counts[RunChangeKind.modified], greaterThanOrEqualTo(1));
  });

  test('不同包名不可比较；缺快照也不可比较', () {
    final mismatch = RunComparison.compare(
      _run(),
      _run(id: 'r2', packageName: 'com.other.app'),
    );
    expect(mismatch.comparable, isFalse);
    expect(mismatch.notComparableReason, 'package_mismatch');

    final missing =
        RunComparison.compare(_run(), _run(id: 'r2', snapshot: false));
    expect(missing.comparable, isFalse);
    expect(missing.notComparableReason, 'snapshot_missing');
  });

  test('制品清单：新增与移除的文件', () {
    final left = _run(artifacts: [
      {'path': 'lib/arm64-v8a/liba.so', 'kind': 'nativeLibrary'},
      {'path': 'assets/old.dat', 'kind': 'asset'},
    ]);
    final right = _run(id: 'r2', artifacts: [
      {'path': 'lib/arm64-v8a/liba.so', 'kind': 'nativeLibrary'},
      {'path': 'assets/new.dat', 'kind': 'asset'},
    ]);
    final result = RunComparison.compare(left, right);
    final changes = {for (final e in result.artifacts) e.id: e.change};
    expect(changes['assets/old.dat'], RunChangeKind.removed);
    expect(changes['assets/new.dat'], RunChangeKind.added);
    expect(changes.containsKey('lib/arm64-v8a/liba.so'), isFalse);
  });

  test('SDK 与覆盖状态差异', () {
    final left = _run(
      coverage: {'manifest': 'full', 'dex': 'full'},
      nativeGroups: [
        {'label': 'Flutter'},
      ],
    );
    final right = _run(
      id: 'r2',
      coverage: {'manifest': 'partial', 'dex': 'full'},
      nativeGroups: [
        {'label': 'Flutter'},
        {'label': 'OkHttp'},
      ],
    );
    final result = RunComparison.compare(left, right);
    final sdk = {for (final e in result.sdks) e.id: e.change};
    expect(sdk['OkHttp'], RunChangeKind.added);
    final cov = {for (final e in result.coverage) e.id: e.change};
    expect(cov['manifest'], RunChangeKind.modified);
    expect(cov.containsKey('dex'), isFalse);
  });

  test('SBOM 组件：版本变化记 modified，新增记 added', () {
    final left = _run(snapshot: true, extra: {
      'reportSchemaVersion': 15,
      'application': {'packageName': 'com.demo', 'versionName': '1.0'},
      'sbom': {
        'componentCount': 2,
        'components': [
          {'id': 'cmp_a', 'name': 'alpha', 'version': '1.0.0'},
          {'id': 'cmp_b', 'name': 'beta', 'version': '2.0.0'},
        ],
      },
    });
    final right = _run(snapshot: true, extra: {
      'reportSchemaVersion': 15,
      'application': {'packageName': 'com.demo', 'versionName': '1.0'},
      'sbom': {
        'componentCount': 2,
        'components': [
          {'id': 'cmp_a', 'name': 'alpha', 'version': '1.1.0'},
          {'id': 'cmp_c', 'name': 'gamma', 'version': '3.0.0'},
        ],
      },
    });
    final result = RunComparison.compare(left, right);
    final byId = {for (final entry in result.components) entry.id: entry};
    expect(byId['cmp_a']!.change, RunChangeKind.modified);
    expect(byId['cmp_a']!.label, 'alpha@1.1.0');
    expect(byId['cmp_b']!.change, RunChangeKind.removed);
    expect(byId['cmp_c']!.change, RunChangeKind.added);
  });

  test('SBOM 组件：许可证声明变化记 modified', () {
    final left = _run(snapshot: true, extra: {
      'reportSchemaVersion': 16,
      'application': {'packageName': 'com.demo', 'versionName': '1.0'},
      'sbom': {
        'componentCount': 1,
        'components': [
          {
            'id': 'cmp_a',
            'name': 'alpha',
            'version': '1.0.0',
            'licenses': ['MIT'],
          },
        ],
      },
    });
    final right = _run(snapshot: true, extra: {
      'reportSchemaVersion': 16,
      'application': {'packageName': 'com.demo', 'versionName': '1.0'},
      'sbom': {
        'componentCount': 1,
        'components': [
          {
            'id': 'cmp_a',
            'name': 'alpha',
            'version': '1.0.0',
            'licenses': ['Apache-2.0'],
          },
        ],
      },
    });
    final result = RunComparison.compare(left, right);
    final entry = result.components.single;
    expect(entry.change, RunChangeKind.modified);
    expect(entry.left, 'alpha@1.0.0 [MIT]');
    expect(entry.right, 'alpha@1.0.0 [Apache-2.0]');
    expect(entry.label, 'alpha@1.0.0 [Apache-2.0]');
  });
}
