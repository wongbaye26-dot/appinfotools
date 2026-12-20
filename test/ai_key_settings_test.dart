// 设置页的 AI Key 状态文案与回填：钥匙串可用 / 不可用两种情形。
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/models/ai/ai_provider_settings.dart';
import 'package:apk_info_tool/pages/setting_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeBackend implements AiCredentialBackend {
  _FakeBackend({this.fail = false, Map<String, String>? initial})
      : values = {...?initial};

  final bool fail;
  final Map<String, String> values;

  @override
  Future<String?> read(String providerId) async {
    if (fail) throw StateError('keyring unavailable');
    return values[providerId];
  }

  @override
  Future<void> write(String providerId, String value) async {
    if (fail) throw StateError('keyring unavailable');
    values[providerId] = value;
  }

  @override
  Future<void> delete(String providerId) async {
    if (fail) throw StateError('keyring unavailable');
    values.remove(providerId);
  }
}

Future<void> _pumpSettings(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1000, 4000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      child: TranslationProvider(child: const MaterialApp(home: SettingPage())),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final store = AiSessionCredentials.instance;

  tearDown(() {
    store.attachBackend(null);
  });

  testWidgets('钥匙串可用时：显示系统钥匙串提示，并回填已存 Key', (tester) async {
    store.attachBackend(_FakeBackend(initial: {'deepseek': 'sk-stored'}));
    await store.load();

    await _pumpSettings(tester);

    final hint = find.text(t.settings.ai_key_hint);
    await tester.ensureVisible(hint);
    expect(hint, findsOneWidget);
    expect(find.text(t.settings.ai_key_session_only), findsNothing);

    final fields = tester.widgetList<TextField>(find.byType(TextField));
    expect(
      fields.any((f) => f.controller?.text == 'sk-stored'),
      isTrue,
      reason: '启动后应从钥匙串读回已保存的 Key',
    );
  });

  testWidgets('钥匙串不可用时：显示仅本次运行有效提示', (tester) async {
    store.attachBackend(_FakeBackend(fail: true));
    await store.load();

    await _pumpSettings(tester);

    final hint = find.text(t.settings.ai_key_session_only);
    await tester.ensureVisible(hint);
    expect(hint, findsOneWidget);
    expect(find.text(t.settings.ai_key_hint), findsNothing);
  });
}
