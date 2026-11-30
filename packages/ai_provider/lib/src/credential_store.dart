/// 凭据存储抽象。
///
/// Stage 2 只提供内存实现：应用还没有 AI 设置界面，写系统凭据库需要新增
/// 原生插件（flutter_secure_storage）与三平台配置，属于 Stage 4 的决定。
/// 接口先定下来，避免 Provider 层直接依赖某种存储实现。
abstract class CredentialStore {
  Future<String?> read(String providerId);

  Future<void> write(String providerId, String secret);

  Future<void> delete(String providerId);
}

class MemoryCredentialStore implements CredentialStore {
  final Map<String, String> _values = {};

  @override
  Future<String?> read(String providerId) async => _values[providerId];

  @override
  Future<void> write(String providerId, String secret) async {
    _values[providerId] = secret;
  }

  @override
  Future<void> delete(String providerId) async {
    _values.remove(providerId);
  }
}
