import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/pages/batch_page.dart';
import 'package:apk_info_tool/theme/v4_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Map<String, dynamic> _outcome() => {
      'platform': 'android',
      'archiveType': 'APK',
      'file': {'size': 1234},
      'package': {
        'name': 'com.example.batch',
        'label': 'Batch Demo',
        'versionName': '2.0.0',
      },
      'signature': {
        'certificates': [
          {'sha256': 'cd' * 32, 'subject': 'CN=Batch'},
        ],
      },
      'security': {
        'findingCount': 2,
        'severityCounts': {'p0': 1, 'p1': 1},
        'findings': [
          {'ruleId': 'R-P0', 'severity': 'p0'},
          {'ruleId': 'R-P1', 'severity': 'p1'},
        ],
      },
    };

void main() {
  testWidgets('选择文件后自动开始分析并显示汇总行', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: TranslationProvider(
          child: MaterialApp(
            theme: buildV4Theme(
              seed: V4Colors.violet,
              brightness: Brightness.light,
            ),
            home: Scaffold(
              body: BatchPage(
                filePicker: () async => ['/tmp/demo.apk'],
                analyzer: (path) async => _outcome(),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('No packages yet'), findsOneWidget);

    await tester.tap(find.text('Select Packages').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('demo.apk'), findsOneWidget);
    expect(find.text('com.example.batch'), findsOneWidget);
    expect(find.text('Batch Demo'), findsNothing); // 表格只展示包名/版本
    expect(find.text('2.0.0'), findsOneWidget);
    expect(find.text('P0 1'), findsOneWidget);
    expect(find.text('P1 1'), findsOneWidget);
    expect(find.textContaining('Done'), findsOneWidget);
  });

  testWidgets('同源聚类：同包名同签名归为一组，其他进未归组', (tester) async {
    Map<String, dynamic> outcomeFor(String path) {
      final other = path.endsWith('other.apk');
      return {
        'platform': 'android',
        'archiveType': 'APK',
        'file': {'size': 1234},
        'package': {
          'name': other ? 'com.other.app' : 'com.example.batch',
          'label': other ? 'Other' : 'Batch Demo',
          'versionName': other ? '9.9' : '2.0.0',
        },
        'signature': {
          'certificates': [
            {'sha256': (other ? 'ef' : 'cd') * 32, 'subject': 'CN=X'},
          ],
        },
        'security': {
          'findingCount': 0,
          'severityCounts': <String, int>{},
          'findings': <Map<String, dynamic>>[],
        },
      };
    }

    await tester.pumpWidget(
      ProviderScope(
        child: TranslationProvider(
          child: MaterialApp(
            theme: buildV4Theme(
              seed: V4Colors.violet,
              brightness: Brightness.light,
            ),
            home: Scaffold(
              body: BatchPage(
                filePicker: () async =>
                    ['/tmp/v1.apk', '/tmp/v2.apk', '/tmp/other.apk'],
                analyzer: (path) async => outcomeFor(path),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Select Packages').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));

    // 聚类开关出现；默认是平铺列表。
    expect(find.text('Group by origin'), findsOneWidget);
    expect(find.textContaining('Group 1'), findsNothing);

    await tester.tap(find.text('Group by origin'));
    await tester.pump();

    expect(find.text('Group 1'), findsOneWidget);
    expect(find.text('Same signing certificate'), findsOneWidget);
    expect(find.text('Same package name'), findsOneWidget);
    expect(find.text('2 packages'), findsOneWidget);
    expect(find.text('Unclustered (1)'), findsOneWidget);
    expect(find.textContaining('not proof of a common origin'), findsOneWidget);
    // 三行文件都还在。
    expect(find.text('v1.apk'), findsOneWidget);
    expect(find.text('v2.apk'), findsOneWidget);
    expect(find.text('other.apk'), findsOneWidget);
  });
}
