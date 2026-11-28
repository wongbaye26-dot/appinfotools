import 'dart:convert';
import 'dart:io';

import 'package:app_analysis/app_analysis.dart';
import 'package:test/test.dart';

void main() {
  final fixture = File('../../test/fixtures/apk/icon-png.apk');

  test('真实夹具：产出 CLI 结构且可 JSON 编码', () async {
    expect(fixture.existsSync(), isTrue, reason: '夹具缺失时不能静默通过');
    final outcome = await HeadlessAnalyzer.analyze(fixture.path);
    expect(outcome, isNotNull);
    final json = outcome!.json;
    expect(json['schema'], HeadlessAnalyzer.schemaVersion);
    expect(json['platform'], 'android');
    expect((json['package'] as Map)['name'], isNotNull);
    expect(json['permissions'], isA<List>());
    expect(json['components'], isA<List>());
    expect(json['security'], isA<Map>());
    expect((json['security'] as Map)['engineVersion'], isA<String>());
    // 结构化字段必须能序列化（CLI 的 stdout 契约）。
    expect(() => jsonEncode(json), returnsNormally);
  });

  test('不存在的路径抛 SignalException', () async {
    expect(
      () => HeadlessAnalyzer.analyze('/tmp/definitely-missing.apk'),
      throwsA(isA<SignalException>()),
    );
  });

  test('.ipa 明确报「尚未接入」而不是假装成功', () async {
    final dir = Directory.systemTemp.createTempSync('ipa-cli');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/demo.ipa')..writeAsBytesSync([0]);
    expect(
      () => HeadlessAnalyzer.analyze(file.path),
      throwsA(
        isA<SignalException>().having(
          (e) => e.message,
          'message',
          contains('尚未接入'),
        ),
      ),
    );
  });
}
