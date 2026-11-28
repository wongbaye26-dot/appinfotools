import 'dart:io';

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/utils/scan_profile_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('scan-profile-');
    ScanProfileStore.instance.debugUseDirectory(dir);
  });

  tearDown(() async {
    ScanProfileStore.instance.debugUseDirectory(null);
    await dir.delete(recursive: true);
  });

  test('默认配置：无自定义规则，activeId 为内置', () async {
    await ScanProfileStore.instance.ensureLoaded();
    expect(
        ScanProfileStore.instance.activeId, ScanProfileStore.builtInProfileId);
    expect(ScanProfileStore.instance.activeRules, isEmpty);
  });

  test('保存配置并设为当前，规则去重复读一致', () async {
    await ScanProfileStore.instance.save(
      const ScanProfileBundle(
        id: 'team',
        name: '团队规则',
        rules: [
          CustomRule(
            id: 'http',
            name: '明文 HTTP',
            kind: CustomRuleKind.textContent,
            pattern: r'http://',
          ),
        ],
      ),
    );
    await ScanProfileStore.instance.setActive('team');

    expect(ScanProfileStore.instance.activeId, 'team');
    expect(ScanProfileStore.instance.activeRules, hasLength(1));

    // 重新加载（模拟下次启动）仍能读回。
    ScanProfileStore.instance.debugUseDirectory(dir);
    await ScanProfileStore.instance.ensureLoaded();
    expect(ScanProfileStore.instance.activeId, 'team');
    expect(ScanProfileStore.instance.activeProfile.name, '团队规则');
  });

  test('导出后再导入可恢复配置', () async {
    await ScanProfileStore.instance.save(
      const ScanProfileBundle(
        id: 'backup',
        name: '备份配置',
        rules: [
          CustomRule(
            id: 'so',
            name: '原生库',
            kind: CustomRuleKind.nativeLibrary,
            pattern: 'lib/*/libcrypto*.so',
          ),
        ],
      ),
    );
    final json = ScanProfileStore.instance.exportJson();

    ScanProfileStore.instance.debugUseDirectory(dir);
    await ScanProfileStore.instance.ensureLoaded();
    await ScanProfileStore.instance.clear();
    expect(ScanProfileStore.instance.profiles, hasLength(1)); // 只剩内置

    final count = await ScanProfileStore.instance.importJson(json);
    expect(count, 1);
    expect(ScanProfileStore.instance.profiles, hasLength(2));
    expect(
      ScanProfileStore.instance.profiles.last.rules.single.id,
      'so',
    );
  });

  test('坏规则让导入失败并说明原因', () async {
    await expectLater(
      ScanProfileStore.instance.importJson(
        '{"profiles":[{"id":"x","name":"x","rules":[{"id":"bad","name":"bad","kind":"text_content","pattern":"(["}]}]}',
      ),
      throwsA(isA<CustomRuleException>()),
    );
    await expectLater(
      ScanProfileStore.instance.importJson('not json'),
      throwsA(isA<CustomRuleException>()),
    );
  });

  test('坏文件回落到内置默认而不是抛错', () async {
    File('${dir.path}/scan_profiles.json').writeAsStringSync('{oops');
    ScanProfileStore.instance.debugUseDirectory(dir);
    await ScanProfileStore.instance.ensureLoaded();
    expect(ScanProfileStore.instance.profiles, hasLength(1));
    expect(ScanProfileStore.instance.activeRules, isEmpty);
  });

  test('扫描器开关：落盘往返、未知阶段忽略', () async {
    final store = ScanProfileStore.instance;
    await store.ensureLoaded();
    await store.save(const ScanProfileBundle(
      id: 'custom',
      name: '自定义',
      disabledStages: {ScanStage.secrets, ScanStage.sbom},
    ));
    await store.setActive('custom');
    store.debugUseDirectory(dir);
    await store.ensureLoaded();
    await store.setActive('custom');
    final active = store.activeProfile;
    expect(active.isStageEnabled(ScanStage.secrets), isFalse);
    expect(active.isStageEnabled(ScanStage.sbom), isFalse);
    expect(active.isStageEnabled(ScanStage.dexGraph), isTrue);
    expect(store.isStageEnabled(ScanStage.vulnerabilities), isTrue);
  });

  test('disabledStages 里的未知名称在读取时被丢弃', () async {
    final file = File('${dir.path}/scan_profiles.json');
    file.writeAsStringSync(
      '{"schemaVersion":1,"activeId":"custom","profiles":['
      '{"id":"custom","name":"x","rules":[],'
      '"disabledStages":["secrets","not_a_stage"]}]}',
    );
    final store = ScanProfileStore.instance;
    store.debugUseDirectory(dir);
    await store.ensureLoaded();
    await store.setActive('custom');
    expect(store.activeProfile.disabledStages, {ScanStage.secrets});
  });
}
