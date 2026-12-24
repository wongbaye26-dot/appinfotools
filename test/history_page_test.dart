import 'dart:io';

import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/models/analysis/analysis_run.dart';
import 'package:apk_info_tool/models/analysis/package_analysis_result.dart';
import 'package:apk_info_tool/pages/history_page.dart';
import 'package:apk_info_tool/theme/v4_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apk_info_tool/utils/analysis_run_repository.dart';

void main() {
  testWidgets('历史页展示真实 run，并给出删除入口', (tester) async {
    final run = AnalysisRun(
      id: 'analysis_1_abcdef12',
      toolVersion: '2.11.0',
      appName: 'SUN',
      platform: PackagePlatform.ios,
      packagePath: '/tmp/sun_signed.ipa',
      packageSha256: 'abc123',
      startedAt: DateTime.utc(2026, 11, 27, 12),
      completedAt: DateTime.utc(2026, 11, 27, 12, 0, 2),
      status: AnalysisRunStatus.success,
    );

    await tester.pumpWidget(
      ProviderScope(
        child: TranslationProvider(
          child: MaterialApp(
            theme: buildV4Theme(
              seed: V4Colors.violet,
              brightness: Brightness.dark,
            ),
            home: HistoryPage(
                loader: () async => [AnalysisRunSummary.fromRun(run)]),
          ),
        ),
      ),
    );
    // 第一次 pump 启动 Future；第二次让 FutureBuilder 拿到结果。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('SUN'), findsOneWidget);
    expect(find.text('SUCCESS'), findsOneWidget);
    expect(find.text('/tmp/sun_signed.ipa'), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline), findsOneWidget);
    // 没有快照的 run：存档按钮存在但禁用。
    final archived = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.description_outlined),
    );
    expect(archived.onPressed, isNull);
  });

  testWidgets('有存档快照时展示只读报告，不重新解析', (tester) async {
    final snapshot = <String, dynamic>{
      'reportSchemaVersion': 16,
      'generatedAt': '2026-11-27T12:00:02.000Z',
      'findings': [
        {'id': 'a'},
        {'id': 'b'},
      ],
      'application': {
        'permissionDetails': [
          {'name': 'android.permission.INTERNET'},
        ],
      },
      'libraries': {'identifiedSdkCount': 3},
    };
    final run = AnalysisRun(
      id: 'analysis_2_abcdef34',
      toolVersion: '2.11.1',
      appName: 'Demo',
      platform: PackagePlatform.android,
      packagePath: '/tmp/demo.apk',
      startedAt: DateTime.utc(2026, 11, 27, 12),
      completedAt: DateTime.utc(2026, 11, 27, 12, 0, 2),
      status: AnalysisRunStatus.success,
      snapshot: snapshot,
    );
    final repo = _FakeRunRepository.single(run);

    await tester.pumpWidget(
      ProviderScope(
        child: TranslationProvider(
          child: MaterialApp(
            theme: buildV4Theme(
              seed: V4Colors.violet,
              brightness: Brightness.dark,
            ),
            home: HistoryPage(repository: repo),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final archived = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.description_outlined),
    );
    expect(archived.onPressed, isNotNull);

    await tester
        .tap(find.widgetWithIcon(IconButton, Icons.description_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text(t.history.snapshot_title), findsOneWidget);
    expect(find.text(t.history.snapshot_hint), findsOneWidget);
    // 摘要事实来自快照本身：schema 11 / 2 findings / 1 permission / 3 SDKs。
    expect(
      find.textContaining('schema v16 · 2026-11-27T12:00:02.000Z'),
      findsOneWidget,
    );
    expect(find.textContaining('2 findings'), findsOneWidget);
    expect(find.textContaining('1 permissions'), findsOneWidget);
    expect(find.textContaining('3 SDKs'), findsOneWidget);
    // 原始 JSON 可见。
    expect(find.textContaining('"reportSchemaVersion": 16'), findsOneWidget);
  });

  testWidgets('两个 run 可对比：显示条数与差异分组', (tester) async {
    Map<String, dynamic> snapshot(String version, String permission) => {
          'reportSchemaVersion': 16,
          'application': {
            'packageName': 'com.example.demo',
            'versionName': version,
            'permissions': [permission],
          },
          'findings': const [],
          'coverage': {
            'entries': [
              {'id': 'manifest', 'status': 'full'},
            ],
          },
        };
    final first = AnalysisRun(
      id: 'run_a',
      toolVersion: '2.11.1',
      appName: 'Demo',
      platform: PackagePlatform.android,
      packagePath: '/tmp/demo-a.apk',
      startedAt: DateTime.utc(2026, 11, 27, 12),
      status: AnalysisRunStatus.success,
      snapshot: snapshot('1.0.0', 'android.permission.CAMERA'),
    );
    final second = AnalysisRun(
      id: 'run_b',
      toolVersion: '2.11.1',
      appName: 'Demo',
      platform: PackagePlatform.android,
      packagePath: '/tmp/demo-b.apk',
      startedAt: DateTime.utc(2026, 11, 28, 12),
      status: AnalysisRunStatus.success,
      snapshot: snapshot('1.1.0', 'android.permission.READ_SMS'),
    );
    final repo = _FakeRunRepository([first, second]);

    await tester.pumpWidget(
      ProviderScope(
        child: TranslationProvider(
          child: MaterialApp(
            theme: buildV4Theme(
              seed: V4Colors.violet,
              brightness: Brightness.dark,
            ),
            home: HistoryPage(repository: repo),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester
        .tap(find.widgetWithIcon(IconButton, Icons.compare_arrows).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text(t.history.compare_pick), findsOneWidget);
    // 选另一条（另一条只有一条可选）。
    await tester.tap(
      find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(ListTile),
          )
          .first,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text(t.history.compare_title), findsOneWidget);
    expect(find.textContaining(t.history.compare_facts), findsWidgets);
    expect(find.textContaining(t.history.compare_permissions), findsWidgets);
    expect(find.textContaining(t.history.compare_modified), findsWidgets);
  });

  testWidgets('中文界面下运行状态标签本地化，不是枚举名', (tester) async {
    // 语言包是 deferred：widget 测试的 fake async 里直接 await 会死锁，
    // 必须放进 runAsync 用真实事件循环加载。
    await tester.runAsync(() => LocaleSettings.setLocaleRaw('zh-CN'));
    AnalysisRun run(String id, AnalysisRunStatus status) => AnalysisRun(
          id: id,
          toolVersion: '3.1.0',
          appName: 'SUN',
          platform: PackagePlatform.ios,
          packagePath: '/tmp/$id.ipa',
          startedAt: DateTime.utc(2026, 11, 27, 12),
          status: status,
        );
    await tester.pumpWidget(
      ProviderScope(
        child: TranslationProvider(
          child: MaterialApp(
            theme: buildV4Theme(
              seed: V4Colors.violet,
              brightness: Brightness.dark,
            ),
            home: HistoryPage(
              loader: () async => [
                AnalysisRunSummary.fromRun(run('a', AnalysisRunStatus.success)),
                AnalysisRunSummary.fromRun(run('b', AnalysisRunStatus.failed)),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('成功'), findsOneWidget);
    expect(find.text('失败'), findsOneWidget);
    expect(find.text('SUCCESS'), findsNothing);
    expect(find.text('FAILED'), findsNothing);
    await tester.runAsync(() => LocaleSettings.setLocaleRaw('en'));
  });
}

/// 只读内存替身，避免 widget 测试里在 fake-async 区做真实文件 IO。
class _FakeRunRepository extends AnalysisRunRepository {
  final List<AnalysisRun> runs;

  _FakeRunRepository.single(AnalysisRun run) : this([run]);

  _FakeRunRepository(this.runs) : super(Directory.systemTemp);

  @override
  Future<List<AnalysisRunSummary>> list({int limit = 50}) async =>
      [for (final run in runs) AnalysisRunSummary.fromRun(run)];

  @override
  Future<AnalysisRun?> read(String id) async {
    for (final run in runs) {
      if (run.id == id) return run;
    }
    return null;
  }
}
