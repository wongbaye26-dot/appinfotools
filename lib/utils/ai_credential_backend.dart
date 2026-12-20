import 'package:apk_info_tool/models/ai/ai_provider_settings.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 系统钥匙串实现：macOS Keychain / Windows Credential Manager /
/// Linux Secret Service（libsecret）。
///
/// macOS 用 `usesDataProtectionKeychain: false`：本应用是自签名分发、未开
/// 沙箱，也没有 Keychain Sharing 的团队前缀；Data Protection Keychain 需要
/// `keychain-access-groups` entitlement，ad-hoc 签名下写入会失败
/// （errSecMissingEntitlement）。走登录钥匙串（legacy keychain）不需要
/// entitlement；升级到新版本后系统可能重新询问是否允许访问 —— 读写失败时
/// 上层会降级为仅内存，不会崩溃。
///
/// 键名带 `apk_info_tool.ai_key.` 前缀，避免与其它应用或插件的条目混淆。
class SecureAiCredentialBackend implements AiCredentialBackend {
  SecureAiCredentialBackend({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              mOptions: MacOsOptions(
                usesDataProtectionKeychain: false,
                accessibility: KeychainAccessibility.first_unlock,
              ),
            );

  static const String keyPrefix = 'apk_info_tool.ai_key.';

  final FlutterSecureStorage _storage;

  String _key(String providerId) => '$keyPrefix$providerId';

  @override
  Future<String?> read(String providerId) =>
      _storage.read(key: _key(providerId));

  @override
  Future<void> write(String providerId, String value) =>
      _storage.write(key: _key(providerId), value: value);

  @override
  Future<void> delete(String providerId) =>
      _storage.delete(key: _key(providerId));
}
