// Android 图标目录卡片：列出包内图标候选（目录 + 文件名、格式、DPI），点击切换。
import 'package:apk_info_tool/apkparser/apk_info.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/pages/info_page.dart';
import 'package:apk_info_tool/providers/info_page_provider.dart';
import 'package:apk_info_tool/widgets/android_icon_catalog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('列出候选路径、格式与 DPI，点击行触发切换', (tester) async {
    final candidates = [
      IconCandidate.fromPath('res/mipmap-xxxhdpi-v4/ic_launcher.png'),
      IconCandidate.fromPath('res/mipmap-anydpi-v26/ic_launcher.xml'),
    ];
    var tapped = -1;

    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          home: Scaffold(
            body: AndroidIconCatalog(
              candidates: candidates,
              selectedIndex: 1,
              onSelect: (i) => tapped = i,
            ),
          ),
        ),
      ),
    );

    expect(find.text(t.icon.catalog_title), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('res/mipmap-xxxhdpi-v4/ic_launcher.png'), findsOneWidget);
    expect(find.text('res/mipmap-anydpi-v26/ic_launcher.xml'), findsOneWidget);
    expect(find.text(t.icon.bitmap_label(format: 'PNG', dpi: 'xxxhdpi')),
        findsOneWidget);
    expect(
      find.text(t.icon.vector_label(dpi: candidates[1].dpiLabel!)),
      findsOneWidget,
    );
    // 选中项只有一个实心单选标记。
    expect(find.byIcon(Icons.radio_button_checked), findsOneWidget);
    expect(find.byIcon(Icons.radio_button_unchecked), findsOneWidget);

    await tester.tap(find.text('res/mipmap-xxxhdpi-v4/ic_launcher.png'));
    expect(tapped, 0);
  });

  testWidgets('没有候选时显示空态文案', (tester) async {
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          home: Scaffold(
            body: AndroidIconCatalog(
              candidates: const [],
              selectedIndex: 0,
              onSelect: (_) {},
            ),
          ),
        ),
      ),
    );

    expect(find.text(t.icon.catalog_title), findsOneWidget);
    expect(find.text(t.icon.catalog_empty), findsOneWidget);
    expect(find.text(t.icon.catalog_hint), findsNothing);
  });

  testWidgets('Android 详情页展示图标目录卡片', (tester) async {
    tester.view.physicalSize = const Size(1200, 6000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final info = ApkInfo()
      ..packageName = 'com.example'
      ..label = '示例'
      ..iconCandidates = [
        IconCandidate.fromPath('res/mipmap-xxxhdpi-v4/ic_launcher.png'),
        IconCandidate.fromPath('res/mipmap-xxhdpi-v4/ic_launcher.png'),
      ];

    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(currentFileStateProvider.notifier).update(
          FileState(
              filePath: '/tmp/Example.apk', fileSize: 1024, apkInfo: info),
        );
    container.read(currentApkInfoProvider.notifier).update(info);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TranslationProvider(
          child: const MaterialApp(home: Scaffold(body: APKInfoPage())),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(AndroidIconCatalog), findsOneWidget);
    expect(find.text(t.icon.catalog_title), findsOneWidget);
    expect(find.text('res/mipmap-xxxhdpi-v4/ic_launcher.png'), findsOneWidget);
    expect(find.text('res/mipmap-xxhdpi-v4/ic_launcher.png'), findsOneWidget);
  });
}
