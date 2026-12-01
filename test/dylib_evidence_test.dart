import 'dart:io';

import 'package:apk_info_tool/ipaparser/ipa_analysis.dart';
import 'package:apk_info_tool/utils/dylib_evidence.dart';
import 'package:apk_info_tool/utils/zip_helper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('真实 IPA：注入 dylib 生成带能力与域名的证据', () async {
    final path = Platform.environment['IOS_DYLIB_IPA'];
    if (path == null || !File(path).existsSync()) {
      markTestSkipped('IOS_DYLIB_IPA 未指向可用的 IPA');
      return;
    }
    final helper = ZipHelper();
    await helper.open(path);
    final analysis = IpaAnalysisReader.analyze(helper.archive!);
    final items = buildDylibEvidence(analysis);
    expect(items, isNotEmpty);
    for (final item in items) {
      expect(item.id, startsWith('dylib:'));
      expect(item.summary, contains('capabilities='));
      expect((item.payload as Map)['path'], contains('.dylib'));
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}
