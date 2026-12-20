// SecureAiCredentialBackend 的 Linux 探测门控：没有 Secret Service 时不碰插件。
import 'package:apk_info_tool/models/ai/ai_provider_settings.dart';
import 'package:apk_info_tool/utils/ai_credential_backend.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  test('Linux 探测不到 Secret Service：不调用插件，抛可捕获的不可用', () async {
    var probes = 0;
    final backend = SecureAiCredentialBackend(
      isLinux: true,
      linuxSecretServiceProbe: () async {
        probes++;
        return false;
      },
    );

    await expectLater(
      backend.read('deepseek'),
      throwsA(isA<AiCredentialStoreUnavailable>()),
    );
    await expectLater(
      backend.write('deepseek', 'sk-x'),
      throwsA(isA<AiCredentialStoreUnavailable>()),
    );
    await expectLater(
      backend.delete('deepseek'),
      throwsA(isA<AiCredentialStoreUnavailable>()),
    );
    expect(probes, 1, reason: '探测结果应缓存，多次调用只探测一次');
  });

  test('Linux 探测抛异常：按不可用处理', () async {
    final backend = SecureAiCredentialBackend(
      isLinux: true,
      linuxSecretServiceProbe: () async => throw StateError('probe failed'),
    );
    await expectLater(
      backend.read('deepseek'),
      throwsA(isA<AiCredentialStoreUnavailable>()),
    );
  });

  test('Linux 探测到 Secret Service：读写删走插件', () async {
    final backend = SecureAiCredentialBackend(
      isLinux: true,
      linuxSecretServiceProbe: () async => true,
    );

    expect(await backend.read('deepseek'), isNull);
    await backend.write('deepseek', 'sk-linux');
    expect(await backend.read('deepseek'), 'sk-linux');
    await backend.delete('deepseek');
    expect(await backend.read('deepseek'), isNull);
  });

  test('非 Linux 不探测，直接走钥匙串', () async {
    var probes = 0;
    final backend = SecureAiCredentialBackend(
      isLinux: false,
      linuxSecretServiceProbe: () async {
        probes++;
        return false;
      },
    );

    await backend.write('openai', 'sk-o');
    expect(await backend.read('openai'), 'sk-o');
    expect(probes, 0);
  });

  test('不可用后端接入会话：降级为仅内存，不抛异常', () async {
    final store = AiSessionCredentials.instance;
    store.attachBackend(
      SecureAiCredentialBackend(
        isLinux: true,
        linuxSecretServiceProbe: () async => false,
      ),
    );
    addTearDown(() async {
      store.attachBackend(null);
      await store.clear('deepseek');
    });

    await store.load();
    expect(store.loaded, isTrue);
    expect(store.persistent, isFalse);
    expect(store.read('deepseek'), isNull);

    await store.put('deepseek', 'sk-mem');
    expect(store.read('deepseek'), 'sk-mem');
    expect(store.persistent, isFalse);
  });
}
