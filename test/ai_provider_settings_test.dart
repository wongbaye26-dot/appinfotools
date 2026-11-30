import 'package:apk_info_tool/models/ai/ai_provider_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AiProviderSettings', () {
    test('默认值与各服务商默认端点', () {
      final d = AiProviderSettings.defaults();
      expect(d.kind, AiProviderKind.deepseek);
      expect(d.baseUrl, 'https://api.deepseek.com/v1');
      expect(d.model, 'deepseek-chat');

      expect(AiProviderDefaults.of(AiProviderKind.openai).model, 'gpt-4o-mini');
      expect(AiProviderDefaults.of(AiProviderKind.gemini).baseUrl,
          'https://generativelanguage.googleapis.com');
    });

    test('JSON 往返保留字段，且不含 Key', () {
      const settings = AiProviderSettings(
        kind: AiProviderKind.compatible,
        baseUrl: 'https://example.org/v1',
        model: 'my-model',
      );
      final json = settings.toJson();
      expect(json.containsKey('apiKey'), isFalse);
      expect(json.containsKey('key'), isFalse);

      final back = AiProviderSettings.fromJson(json);
      expect(back.kind, AiProviderKind.compatible);
      expect(back.baseUrl, 'https://example.org/v1');
      expect(back.model, 'my-model');
    });

    test('未知 kind 回落到 deepseek，空字段回落到默认值', () {
      final back = AiProviderSettings.fromJson({
        'kind': 'nope',
        'baseUrl': '  ',
        'model': '',
      });
      expect(back.kind, AiProviderKind.deepseek);
      expect(back.baseUrl, 'https://api.deepseek.com/v1');
      expect(back.model, 'deepseek-chat');
    });

    test('空 Key 不构造 Provider', () {
      final settings = AiProviderSettings.defaults();
      expect(settings.buildProvider(null), isNull);
      expect(settings.buildProvider('   '), isNull);
      expect(settings.buildProvider('sk-test'), isNotNull);
    });

    test('会话凭据只在内存里，可清除', () {
      final store = AiSessionCredentials.instance;
      store.put('deepseek', 'sk-a');
      expect(store.has('deepseek'), isTrue);
      expect(store.read('deepseek'), 'sk-a');
      store.clear('deepseek');
      expect(store.has('deepseek'), isFalse);
    });
  });
}
