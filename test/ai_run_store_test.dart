import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:apk_info_tool/models/ai/ai_run_record.dart';
import 'package:apk_info_tool/utils/ai_run_store.dart';

AiRunRecord _record(String id, DateTime at, {String status = 'suspected'}) {
  return AiRunRecord.fromReport(
    id: id,
    createdAt: at,
    mode: 'single',
    title: 'Demo $id',
    markdown: '# 报告 $id',
    resultJson: {
      'schemaVersion': 'ai-report-1',
      'metadata': {
        'provider': 'deepseek',
        'model': 'deepseek-chat',
        'language': 'zh'
      },
      'overall': {'status': status, 'summary': 's'},
      'families': [
        {'family': 'permission_exposure', 'severity': 'high'},
        {'family': 'data_exfiltration', 'severity': 'medium'},
      ],
      'batchesSucceeded': 1,
      'batchesFailed': 0,
      'evidence': [
        {'id': 'ev_1'},
        {'id': 'ev_2'},
      ],
    },
  );
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('ai_runs_test'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('保存后能列出、读取，按时间倒序', () async {
    final store = AiRunStore(dir);
    await store.save(_record('ai_a', DateTime.utc(2026, 12, 1)));
    await store.save(_record('ai_b', DateTime.utc(2026, 12, 2)));

    final list = await store.listSummaries();
    expect(list.map((e) => e.id), ['ai_b', 'ai_a']);
    expect(list.first.severityCounts, {'high': 1, 'medium': 1});
    expect(list.first.evidenceCount, 2);

    final loaded = await store.load('ai_a');
    expect(loaded!.markdown, '# 报告 ai_a');
    expect(loaded.status, 'suspected');
  });

  test('删除只移除目标记录', () async {
    final store = AiRunStore(dir);
    await store.save(_record('ai_a', DateTime.utc(2026, 12, 1)));
    await store.save(_record('ai_b', DateTime.utc(2026, 12, 2)));
    await store.delete('ai_a');
    expect((await store.listSummaries()).map((e) => e.id), ['ai_b']);
    expect(await store.load('ai_a'), isNull);
  });

  test('索引丢失后可从单条文件重建，坏文件跳过', () async {
    final store = AiRunStore(dir);
    await store.save(_record('ai_a', DateTime.utc(2026, 12, 1)));
    File('${dir.path}/ai_runs/index.json').deleteSync();
    File('${dir.path}/ai_runs/broken.json').writeAsStringSync('{oops');

    final rebuilt = await store.rebuildIndex();
    expect(rebuilt.map((e) => e.id), ['ai_a']);
    expect((await store.listSummaries()).length, 1);
  });

  test('超过上限时保留最新，旧文件被删除', () async {
    final store = AiRunStore(dir, maxRuns: 2);
    for (var i = 0; i < 4; i++) {
      await store.save(_record('ai_$i', DateTime.utc(2026, 12, 1 + i)));
    }
    final list = await store.listSummaries();
    expect(list.length, 2);
    expect(list.map((e) => e.id), ['ai_3', 'ai_2']);
    expect(File('${dir.path}/ai_runs/ai_0.json').existsSync(), isFalse);
  });

  test('非法 id 不落盘', () async {
    final store = AiRunStore(dir);
    expect(() => store.save(_record('../evil', DateTime.utc(2026))),
        throwsArgumentError);
  });
}
