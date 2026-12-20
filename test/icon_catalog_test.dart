// 「图标目录」共享组件：Android 与 iOS 用同一个 IconCatalog 展示。
//
// 两页的版式、标题、说明与复制入口一致；平台差异只在行首标记与是否可切换：
// - Android：候选按 DPI 分组，单选标记 + 点击切换当前显示图标；
// - iOS：候选是同一图标的不同分辨率，图片标记、不可切换，最高分辨率高亮；
// - 声明了但取不到的条目（如 Assets.car）：警示标记 + 原因，仍列出不隐藏。
import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/apkparser/apk_info.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/ipaparser/ipa_analysis.dart';
import 'package:apk_info_tool/pages/info_page.dart';
import 'package:apk_info_tool/providers/info_page_provider.dart';
import 'package:apk_info_tool/widgets/copy_icon_button.dart';
import 'package:apk_info_tool/widgets/icon_catalog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ipa_parser/ipa_parser.dart'
    show
        IosBundle,
        IosBundleKind,
        IosIconCandidate,
        IosIconResolution,
        IosIconSource,
        IosImageFormat,
        IosUnresolvedIcon,
        IpaContainer,
        IpaInfoPlist;
import 'package:material_ui/material_ui.dart';

void main() {
  group('IconCatalog — 共享组件', () {
    testWidgets('Android 版式：单选标记 + 点击切换 + 每行复制入口', (tester) async {
      var tapped = -1;
      await tester.pumpWidget(
        TranslationProvider(
          child: MaterialApp(
            home: Scaffold(
              body: IconCatalog(
                hint: t.icon.catalog_hint,
                entries: [
                  IconCatalogEntry(
                    path: 'res/mipmap-xxxhdpi-v4/ic_launcher.png',
                    meta: t.icon.bitmap_label(format: 'PNG', dpi: 'xxxhdpi'),
                    selected: false,
                    onTap: () => tapped = 0,
                  ),
                  IconCatalogEntry(
                    path: 'res/mipmap-anydpi-v26/ic_launcher.xml',
                    meta: t.icon.vector_label(dpi: 'anydpi-v26'),
                    selected: true,
                    onTap: () => tapped = 1,
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text(t.icon.catalog_title), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text(t.icon.catalog_hint), findsOneWidget);
      expect(
          find.text('res/mipmap-xxxhdpi-v4/ic_launcher.png'), findsOneWidget);
      expect(
          find.text('res/mipmap-anydpi-v26/ic_launcher.xml'), findsOneWidget);
      expect(
        find.text(t.icon.bitmap_label(format: 'PNG', dpi: 'xxxhdpi')),
        findsOneWidget,
      );
      expect(find.text(t.icon.vector_label(dpi: 'anydpi-v26')), findsOneWidget);
      // 选中项只有一个实心单选标记。
      expect(find.byIcon(Icons.radio_button_checked), findsOneWidget);
      expect(find.byIcon(Icons.radio_button_unchecked), findsOneWidget);
      expect(find.byType(CopyIconButton), findsNWidgets(2));

      await tester.tap(find.text('res/mipmap-xxxhdpi-v4/ic_launcher.png'));
      expect(tapped, 0);
    });

    testWidgets('iOS 版式：图片标记不可切换，未解析条目带警示与原因', (tester) async {
      await tester.pumpWidget(
        TranslationProvider(
          child: MaterialApp(
            home: Scaffold(
              body: IconCatalog(
                hint: t.icon.catalog_hint_ios,
                entries: [
                  const IconCatalogEntry(
                    path: 'Payload/Example.app/AppIcon60x60@2x.png',
                    meta: 'PNG · 120x120 · 19881 B · [主图标]',
                    selected: true,
                  ),
                  const IconCatalogEntry(
                    path: 'CFBundleIconName=AppIcon',
                    meta: '声明了但取不到 · [资源目录]',
                    detail:
                        'the icon lives in Assets.car and cannot be previewed',
                    unresolved: true,
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text(t.icon.catalog_title), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text(t.icon.catalog_hint_ios), findsOneWidget);
      // iOS 候选不做切换：没有单选标记，条目也没有点击回调。
      expect(find.byIcon(Icons.radio_button_checked), findsNothing);
      expect(find.byIcon(Icons.radio_button_unchecked), findsNothing);
      final catalog = tester.widget<IconCatalog>(find.byType(IconCatalog));
      expect(catalog.entries.every((e) => e.onTap == null), isTrue);
      // 候选高亮、未解析条目警示。
      expect(find.byIcon(Icons.image_outlined), findsWidgets);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(
        find.text('the icon lives in Assets.car and cannot be previewed'),
        findsOneWidget,
      );
      expect(find.byType(CopyIconButton), findsNWidgets(2));
    });

    testWidgets('没有条目时显示空态文案，而不是空的说明', (tester) async {
      await tester.pumpWidget(
        TranslationProvider(
          child: MaterialApp(
            home: Scaffold(
              body: IconCatalog(hint: t.icon.catalog_hint, entries: const []),
            ),
          ),
        ),
      );

      expect(find.text(t.icon.catalog_title), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      expect(find.text(t.icon.catalog_empty), findsOneWidget);
      expect(find.text(t.icon.catalog_hint), findsNothing);
    });
  });

  group('Android / iOS 详情页 — 图标目录', () {
    Future<void> pumpPage(WidgetTester tester, FileState state) async {
      tester.view.physicalSize = const Size(1200, 6000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(currentFileStateProvider.notifier).update(state);
      if (state.apkInfo != null) {
        container.read(currentApkInfoProvider.notifier).update(state.apkInfo);
      }

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: TranslationProvider(
            child: const MaterialApp(home: Scaffold(body: APKInfoPage())),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('Android 详情页：列出候选路径与格式/DPI，可点击切换', (tester) async {
      final info = ApkInfo()
        ..packageName = 'com.example'
        ..label = '示例'
        ..iconCandidates = [
          IconCandidate.fromPath('res/mipmap-xxxhdpi-v4/ic_launcher.png'),
          IconCandidate.fromPath('res/mipmap-xxhdpi-v4/ic_launcher.png'),
        ];

      await pumpPage(
        tester,
        FileState(filePath: '/tmp/Example.apk', fileSize: 1024, apkInfo: info),
      );

      final catalog = tester.widget<IconCatalog>(find.byType(IconCatalog));
      expect(catalog.hint, t.icon.catalog_hint);
      expect(catalog.entries, hasLength(2));
      expect(
        catalog.entries.map((e) => e.path),
        [
          'res/mipmap-xxxhdpi-v4/ic_launcher.png',
          'res/mipmap-xxhdpi-v4/ic_launcher.png',
        ],
      );
      expect(
        catalog.entries.first.meta,
        t.icon.bitmap_label(format: 'PNG', dpi: 'xxxhdpi'),
      );
      expect(catalog.entries.first.selected, isTrue);
      expect(catalog.entries.last.selected, isFalse);
      // Android 可切换。
      expect(catalog.entries.every((e) => e.onTap != null), isTrue);

      expect(find.text(t.icon.catalog_title), findsOneWidget);
      expect(find.byIcon(Icons.radio_button_checked), findsOneWidget);
      expect(find.byIcon(Icons.radio_button_unchecked), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(IconCatalog),
          matching: find.byType(CopyIconButton),
        ),
        findsNWidgets(2),
      );

      // 图标目录在概览 Tab 的「基本信息」之后。
      final basic = tester.getTopLeft(find.text(t.apk_info.basic_info));
      final icon = tester.getTopLeft(find.byType(IconCatalog));
      expect(basic.dy, lessThan(icon.dy));
    });

    testWidgets('iOS 详情页：候选与未解析条目同版式列出，不切换', (tester) async {
      const appPath = 'Payload/Example.app';
      const mainApp = IosBundle(
        kind: IosBundleKind.mainApp,
        path: appPath,
        name: 'Example.app',
        infoPlistPath: '$appPath/Info.plist',
      );
      final infoPlist = IpaInfoPlist(
        bundle: mainApp,
        bundleIdentifier: const FieldValue.extracted(
          'com.example.demo',
          source: FieldSource.infoPlist,
        ),
      );
      final analysis = IpaAnalysis(
        container: const IpaContainer(
          bundles: [mainApp],
          payloadApps: [mainApp],
          hasPayloadDirectory: true,
        ),
        mainApp: mainApp,
        infoPlist: infoPlist,
        icon: const IosIconResolution(
          candidates: [
            IosIconCandidate(
              source: IosIconSource.primaryIconFiles,
              relativePath: 'AppIcon60x60@2x.png',
              archivePath: '$appPath/AppIcon60x60@2x.png',
              size: 19881,
              format: IosImageFormat.png,
              pixelWidth: 120,
              pixelHeight: 120,
            ),
            IosIconCandidate(
              source: IosIconSource.primaryIconFilesIpad,
              relativePath: 'AppIcon76x76@2x~ipad.png',
              archivePath: '$appPath/AppIcon76x76@2x~ipad.png',
              size: 31686,
              format: IosImageFormat.png,
              pixelWidth: 152,
              pixelHeight: 152,
            ),
          ],
          unresolved: [
            IosUnresolvedIcon(
              source: IosIconSource.assetCatalogName,
              declared: 'CFBundleIconName=AppIcon',
              reason: 'the icon lives in Assets.car and cannot be previewed',
            ),
          ],
        ),
      );

      await pumpPage(
        tester,
        FileState(
          filePath: '/tmp/Example.ipa',
          fileSize: 42465437,
          ipaAnalysis: analysis,
        ),
      );

      final catalog = tester.widget<IconCatalog>(find.byType(IconCatalog));
      expect(catalog.hint, t.icon.catalog_hint_ios);
      expect(catalog.entries, hasLength(3));

      final first = catalog.entries[0];
      expect(first.path, '$appPath/AppIcon60x60@2x.png');
      expect(first.meta, contains('PNG'));
      expect(first.meta, contains('120x120'));
      expect(first.meta, contains('19881 B'));
      expect(first.meta, contains(t.ios_info.icon_source_primary));
      expect(first.selected, isTrue);
      expect(first.onTap, isNull);
      expect(first.unresolved, isFalse);

      final second = catalog.entries[1];
      expect(second.path, '$appPath/AppIcon76x76@2x~ipad.png');
      expect(second.meta, contains('152x152'));
      expect(second.meta, contains(t.ios_info.icon_source_ipad));
      expect(second.selected, isFalse);
      expect(second.onTap, isNull);

      final unresolved = catalog.entries[2];
      expect(unresolved.path, 'CFBundleIconName=AppIcon');
      expect(unresolved.meta, contains(t.ios_info.icon_declared_unresolved));
      expect(unresolved.meta, contains(t.ios_info.icon_source_asset_catalog));
      expect(unresolved.detail, contains('Assets.car'));
      expect(unresolved.unresolved, isTrue);
      expect(unresolved.onTap, isNull);

      expect(find.text(t.icon.catalog_title), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.byIcon(Icons.radio_button_checked), findsNothing);
      expect(find.byIcon(Icons.radio_button_unchecked), findsNothing);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(IconCatalog),
          matching: find.byType(CopyIconButton),
        ),
        findsNWidgets(3),
      );

      // 旧的「图标」文本卡已移除；图标目录在基本信息之后、证书摘要之前。
      expect(find.text(t.ios_info.icon_section), findsNothing);
      final basic = tester.getTopLeft(find.text(t.apk_info.basic_info));
      final icon = tester.getTopLeft(find.byType(IconCatalog));
      final cert =
          tester.getTopLeft(find.text(t.ios_info.certificate_chain).first);
      expect(basic.dy, lessThan(icon.dy));
      expect(icon.dy, lessThan(cert.dy));
    });
  });
}
