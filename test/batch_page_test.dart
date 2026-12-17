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
}
