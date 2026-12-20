// 概览页的版式约束（V4 · Paper & Signal）。
//
// 这一页对齐 `docs/prototypes/ui-redesign-v4/renders/02-overview-active.png`。
// 原型是一屏 scrollable 的版式，因此这里钉的是：
// 1. 三个真实尺寸下都**不得溢出**（应用最小窗口 900×600 也要能看）；
// 2. 空态有引导卡 / 拖放区 / 引擎表 / 环境 / 流水线，而不是一片空白；
// 3. 有文件时 Hero + POSTURE + 四张证据卡 + 最近分析 + 会话日志都在；
// 4. 「没读到」渲染成 `—`，不渲染成 0（0 会被读成「一个都没有」）。

import 'package:analysis_model/analysis_model.dart' show ReportSchema;
import 'package:apk_info_tool/apkparser/apk_info.dart';
import 'package:apk_parser/apk_parser.dart'
    show AndroidComponent, ComponentType;
import 'package:apk_info_tool/config.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/providers/info_page_provider.dart';
import 'package:apk_info_tool/ui/overview/overview_page.dart';
import 'package:apk_info_tool/widgets/copy_icon_button.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _minWindow = Size(660, 600);
const _defaultWindow = Size(1040, 800);
const _wideWindow = Size(1440, 900);

/// 「解析中、哈希已到」：没有任何 Android 解析结果。
FileState _state() => const FileState(
      filePath: '/tmp/samples/example-application.ipa',
      fileSize: 42465437,
      sha256Hash:
          'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
    );

/// 字段齐全：包名 / 版本 / minSdk / targetSdk / 权限 / 组件。
FileState _fullState() => FileState(
      filePath: '/tmp/samples/demo-1.2.3.apk',
      fileSize: 42465437,
      sha256Hash:
          'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      apkInfo: ApkInfo()
        ..packageName = 'com.example.demo'
        ..label = 'Demo'
        ..versionName = '1.2.3'
        ..versionCode = 45
        ..sdkVersion = 24
        ..targetSdkVersion = 34
        ..nativeCodes = ['arm64-v8a', 'armeabi-v7a']
        ..usesPermissions = [
          for (var i = 0; i < 12; i++) 'android.permission.P$i'
        ]
        ..components = [
          for (var i = 0; i < 3; i++)
            AndroidComponent(
              type: ComponentType.activity,
              name: 'com.example.demo.Screen$i',
              exported: true,
              hasIntentFilter: true,
            ),
        ],
    );

Future<void> _pump(WidgetTester tester, Size size, {FileState? state}) async {
  SharedPreferences.setMockInitialValues(
      <String, Object>{'recent_files': '[]'});
  await Config.init();
  await Config.loadConfig();

  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final container = ProviderContainer();
  addTearDown(container.dispose);
  final effective = state ?? _state();
  container.read(currentFileStateProvider.notifier).update(effective);
  // 概览页的应用名 / 版本读的是独立的 `currentApkInfoProvider`。
  container.read(currentApkInfoProvider.notifier).update(effective.apkInfo);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: TranslationProvider(
        child: const MaterialApp(home: Scaffold(body: OverviewPage())),
      ),
    ),
  );
  await tester.pump();
  await Config.flushAll();
}

String _visibleText(WidgetTester tester) {
  final buffer = StringBuffer();
  for (final widget in tester.widgetList<Text>(find.byType(Text))) {
    buffer.writeln(widget.data ?? '');
  }
  for (final widget
      in tester.widgetList<SelectableText>(find.byType(SelectableText))) {
    buffer.writeln(widget.data ?? '');
  }
  for (final widget in tester.widgetList<RichText>(find.byType(RichText))) {
    buffer.writeln(widget.text.toPlainText());
  }
  return buffer.toString();
}

void main() {
  group('三个真实尺寸下都不得溢出', () {
    for (final entry in {
      '最小窗口': _minWindow,
      '默认窗口': _defaultWindow,
      '宽窗口': _wideWindow,
      // 用户报告的崩溃尺寸：Windows 最大化后 2048x1089。
      '最大化窗口': const Size(2048, 1089),
    }.entries) {
      testWidgets(entry.key, (tester) async {
        await _pump(tester, entry.value, state: _fullState());
        expect(tester.takeException(), isNull);
      });

      testWidgets('${entry.key}（空态）', (tester) async {
        await _pump(tester, entry.value, state: const FileState());
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('空态：引导 + 引擎 + 环境 + 流水线', () {
    testWidgets('引导文案、拖放区与引擎表都在', (tester) async {
      await _pump(tester, _defaultWindow, state: const FileState());

      final text = _visibleText(tester);
      expect(text, contains(t.overview.hero_headline));
      expect(text, contains(t.overview.choose_file));
      expect(text, contains(t.overview.drop_open));
      expect(text, contains(t.overview.engine));
      expect(text, contains(t.overview.engine_builtin));
      expect(text, contains(t.overview.network_off));
    });

    testWidgets('右栏有环境与流水线，最近分析是空态', (tester) async {
      await _pump(tester, _defaultWindow, state: const FileState());

      final text = _visibleText(tester);
      expect(text, contains(t.overview.environment));
      expect(text, contains(t.overview.env_parser));
      expect(text, contains(t.overview.pipeline));
      expect(text, contains(t.overview.pipeline_drop));
      expect(text, contains(t.overview.no_recent_files));
    });

    testWidgets('引擎表读真实基线条数，报告格式跟随当前 schema 版本', (tester) async {
      await _pump(tester, _defaultWindow, state: const FileState());
      // 基线库与版本号都是异步加载的。
      await tester.pumpAndSettle();

      final text = _visibleText(tester);
      expect(text, contains('schema v${ReportSchema.version}'));
      expect(text, isNot(contains('schema v9')), reason: '不能写死旧 schema 版本');
      expect(text, contains('2 ANDROID / 0 IOS'),
          reason: '基线条数应来自 assets/baseline 的实际条目');
      expect(text, isNot(contains('2.10.6')), reason: '版本号不应有写死的旧默认值');
    });
  });

  group('有文件：Hero / 证据卡 / 日志', () {
    testWidgets('应用名、包名、版本与六格元数据都在', (tester) async {
      await _pump(tester, _defaultWindow, state: _fullState());

      final text = _visibleText(tester);
      expect(text, contains('Demo'));
      expect(text, contains('com.example.demo'));
      expect(text, contains('1.2.3'));
      expect(text, contains('PACKAGE'));
      expect(text, contains('VERSION'));
      expect(text, contains('SIGNATURE'));
      expect(text, contains('TARGET SDK'));
      expect(text, contains('COMPONENTS'));
      expect(text, contains('ENTRY POINTS'));
    });

    testWidgets('四张证据卡：权限 / 组件 / DEX / 原生库', (tester) async {
      await _pump(tester, _wideWindow, state: _fullState());

      final text = _visibleText(tester);
      expect(text, contains(t.overview.stat_permissions));
      expect(text, contains(t.overview.stat_components));
      expect(text, contains(t.overview.stat_dex_files));
      expect(text, contains(t.overview.stat_native_libs));
    });

    testWidgets('POSTURE 卡与会话日志都在', (tester) async {
      await _pump(tester, _wideWindow, state: _fullState());

      final text = _visibleText(tester);
      expect(text, contains('POSTURE / STATIC'));
      expect(text, contains(t.overview.session_log));
      expect(text, contains(t.overview.session_local));
    });
  });

  group('诚实计数', () {
    testWidgets('权限没读到时不渲染成 0', (tester) async {
      await _pump(tester, _wideWindow, state: _state());

      final text = _visibleText(tester);
      expect(text, isNot(contains('0\n${t.overview.stat_permissions}')));
    });
  });

  group('单独复制', () {
    testWidgets('整页文本可选（SelectionArea）', (tester) async {
      await _pump(tester, _defaultWindow, state: _fullState());
      expect(find.byType(SelectionArea), findsOneWidget);
    });

    testWidgets('元数据与 SHA-256 各有独立复制按钮，点击写入剪贴板', (tester) async {
      await _pump(tester, _defaultWindow, state: _fullState());

      final copied = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(() =>
          messenger.setMockMethodCallHandler(SystemChannels.platform, null));

      final packageButton = find.byWidgetPredicate(
        (w) => w is CopyIconButton && w.text == 'com.example.demo',
      );
      expect(packageButton, findsOneWidget);
      await tester.tap(packageButton);
      await tester.pump();
      expect(copied, contains('com.example.demo'));

      final sha = _fullState().sha256Hash!;
      final shaButton = find.byWidgetPredicate(
        (w) => w is CopyIconButton && w.text == sha,
      );
      expect(shaButton, findsOneWidget, reason: 'SHA-256 要能一键复制');
    });
  });

  // 重命名入口曾经只存在于「非紧凑版式」的 FILE 列里：窗口一窄就消失，
  // 而 IPA 因为 `apkInfo` 为 null 从来没有过。这里同时钉住两种情形。
  testWidgets('窄窗口与 IPA 也有重命名入口', (tester) async {
    await _pump(tester, _minWindow);

    expect(find.byTooltip(t.rename.rename_file), findsWidgets);
  });

  testWidgets('宽松版式下重命名同时出现在页头与文件列', (tester) async {
    await _pump(tester, _wideWindow, state: _fullState());

    expect(find.text(t.rename.rename_file), findsWidgets);
  });
}
