import 'package:apk_info_tool/models/ai/ai_provider_settings.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeBackend implements AiCredentialBackend {
  _FakeBackend([Map<String, String>? initial]) : values = {...?initial};

  final Map<String, String> values;
  bool failReads = false;
  bool failWrites = false;

  @override
  Future<String?> read(String providerId) async {
    if (failReads) throw StateError('keychain unavailable');
    return values[providerId];
  }

  @override
  Future<void> write(String providerId, String value) async {
    if (failWrites) throw StateError('keychain unavailable');
    values[providerId] = value;
  }

  @override
  Future<void> delete(String providerId) async {
    if (failWrites) throw StateError('keychain unavailable');
    values.remove(providerId);
  }
}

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

    test('会话凭据只在内存里，可清除', () async {
      final store = AiSessionCredentials.instance;
      store.attachBackend(null);
      await store.clear('deepseek');
      await store.put('deepseek', 'sk-a');
      expect(store.has('deepseek'), isTrue);
      expect(store.read('deepseek'), 'sk-a');
      await store.clear('deepseek');
      expect(store.has('deepseek'), isFalse);
    });
  });

  group('AiSessionCredentials 钥匙串持久化', () {
    final store = AiSessionCredentials.instance;

    setUp(() async {
      store.attachBackend(null);
      for (final kind in AiProviderKind.values) {
        await store.clear(kind.id);
      }
    });

    tearDown(() {
      store.attachBackend(null);
    });

    test('load 从钥匙串读回各服务商的 Key，put/clear 写穿后端', () async {
      final backend = _FakeBackend({'deepseek': 'sk-stored', 'openai': 'sk-o'});
      store.attachBackend(backend);
      expect(store.loaded, isFalse);

      await store.load();
      expect(store.loaded, isTrue);
      expect(store.persistent, isTrue);
      expect(store.read('deepseek'), 'sk-stored');
      expect(store.read('openai'), 'sk-o');
      expect(store.read('gemini'), isNull);

      await store.put('gemini', 'sk-g');
      expect(backend.values['gemini'], 'sk-g');
      expect(store.read('gemini'), 'sk-g');

      await store.clear('openai');
      expect(backend.values.containsKey('openai'), isFalse);
      expect(store.has('openai'), isFalse);
    });

    test('钥匙串读取失败：降级为仅内存，不抛异常', () async {
      final backend = _FakeBackend()..failReads = true;
      store.attachBackend(backend);

      await store.load();
      expect(store.loaded, isTrue);
      expect(store.persistent, isFalse);
      expect(store.read('deepseek'), isNull);
    });

    test('钥匙串写入失败：内存仍保留 Key，persistent 为 false', () async {
      final backend = _FakeBackend()..failWrites = true;
      store.attachBackend(backend);

      await store.put('deepseek', 'sk-mem');
      expect(store.read('deepseek'), 'sk-mem');
      expect(store.persistent, isFalse);
      expect(backend.values.containsKey('deepseek'), isFalse);
    });
  });
}
