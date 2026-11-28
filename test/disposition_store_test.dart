import 'dart:io';

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/utils/disposition_store.dart';
import 'package:apk_info_tool/utils/finding_identity.dart';
import 'package:flutter_test/flutter_test.dart';

SecurityFinding _finding({String location = 'AndroidManifest.xml'}) =>
    SecurityFinding(
      ruleId: 'ANDROID-RULE-A',
      platform: SecurityPlatform.android,
      category: SecurityCategory.photoAccess,
      severity: SecuritySeverity.p2,
      confidence: SecurityConfidence.suspected,
      finding: 'found broad storage access',
      recommendation: 'check why the app needs broad storage',
      evidence: [
        SecurityEvidence(
          source: SecurityEvidenceSource.manifest,
          location: location,
          detail: 'READ_EXTERNAL_STORAGE',
        ),
      ],
    );

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('dispositions');
    DispositionStore.debugUseDirectory(temp);
  });

  tearDown(() async {
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  test('指纹只由平台/规则/首个证据位置决定，与归档路径无关', () {
    final a = FindingIdentity.of(_finding());
    final b = FindingIdentity.of(_finding());
    expect(a, startsWith('v1:'));
    expect(a, b);
    expect(FindingIdentity.of(_finding(location: 'other.xml')), isNot(a));
  });

  test('处置落盘、读回与清除', () async {
    final store = DispositionStore.instance;
    await store.set('v1:x', FindingDisposition.falsePositive, note: '样例');
    expect(
        store.records['v1:x']?.disposition, FindingDisposition.falsePositive);

    final file = File('${temp.path}/dispositions.json');
    expect(file.existsSync(), isTrue);
    expect(file.readAsStringSync(), contains('false_positive'));

    // 新实例从磁盘读回。
    DispositionStore.debugUseDirectory(temp);
    await DispositionStore.instance.ensureLoaded();
    expect(
      DispositionStore.instance.records['v1:x']?.note,
      '样例',
    );

    await DispositionStore.instance.clear('v1:x');
    expect(DispositionStore.instance.records, isEmpty);
  });

  test('损坏的 JSON 会被忽略而不是崩溃', () async {
    File('${temp.path}/dispositions.json').writeAsStringSync('{not json');
    final store = DispositionStore.instance;
    await store.ensureLoaded();
    expect(store.records, isEmpty);
  });
}
