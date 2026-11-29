import 'dart:convert';

import 'package:app_analysis/src/secret_cli.dart';
import 'package:archive/archive.dart';
import 'package:test/test.dart';

Archive _zip(Map<String, String> files) {
  final archive = Archive();
  for (final entry in files.entries) {
    final bytes = utf8.encode(entry.value);
    archive.addFile(ArchiveFile(entry.key, bytes.length, bytes));
  }
  return archive;
}

void main() {
  test('命中写脱敏值，不写明文', () {
    final section = SecretCli.scanArchive(
      _zip({
        'assets/config.json':
            '{"aws":"AKIAIOSFODNN7EXAMPLE","url":"https://example.com"}',
      }),
    );
    expect(section['matchCount'], 1);
    final match = (section['matches'] as List).single as Map;
    expect(match['ruleId'], isNotEmpty);
    expect(match['location'], 'assets/config.json');
    final redacted = match['redactedValue'] as String;
    expect(redacted.contains('AKIAIOSFODNN7EXAMPLE'), isFalse);
    expect(redacted.contains('…'), isTrue);
    expect(jsonEncode(section).contains('AKIAIOSFODNN7EXAMPLE'), isFalse);
  });

  test('只扫文本扩展名，图片与无扩展名条目跳过', () {
    final section = SecretCli.scanArchive(
      _zip({
        'res/icon.png': 'AKIAIOSFODNN7EXAMPLE',
        'META-INF/MANIFEST': 'AKIAIOSFODNN7EXAMPLE',
        'res/raw/data': 'AKIAIOSFODNN7EXAMPLE',
      }),
    );
    expect(section['scannedEntries'], 0);
    expect(section['matchCount'], 0);
  });

  test('超过单条上限的文本不读，计入预算跳过', () {
    final big = 'x' * (SecretCliLimits.maxEntryBytes + 1);
    final section = SecretCli.scanArchive(_zip({'assets/big.txt': big}));
    expect(section['scannedEntries'], 0);
    expect(section['skippedByBudget'], 1);
  });
}
