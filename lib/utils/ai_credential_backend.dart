import 'dart:async';
import 'dart:io';

import 'package:apk_info_tool/models/ai/ai_provider_settings.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 探测 Linux 会话总线上是否存在 Secret Service（`org.freedesktop.secrets`）。
typedef LinuxSecretServiceProbe = Future<bool> Function();

/// 钥匙串后端不可用（例如 Linux 会话总线上没有 Secret Service）。
///
/// 抛给 [AiSessionCredentials] 后会被统一捕获并降级为「仅本次运行有效」。
class AiCredentialStoreUnavailable implements Exception {
  const AiCredentialStoreUnavailable(
      [this.message = 'credential store unavailable']);

  final String message;

  @override
  String toString() => 'AiCredentialStoreUnavailable: $message';
}

/// 默认探测：只发一次 `NameHasOwner`，不触发 libsecret 的会话协商。
///
/// - `SECRET_BACKEND=file` 时 libsecret 走文件后端，不依赖 Secret Service；
/// - 依次尝试 `gdbus`（glib2.0-bin）与 `dbus-send`（dbus），任一可用即可；
/// - 工具缺失、超时、无会话总线都按「不可用」处理。
Future<bool> probeLinuxSecretService() async {
  if (Platform.environment['SECRET_BACKEND'] == 'file') return true;
  const busName = 'org.freedesktop.secrets';
  const attempts = <List<String>>[
    [
      'gdbus',
      'call',
      '--session',
      '--dest',
      'org.freedesktop.DBus',
      '--object-path',
      '/org/freedesktop/DBus',
      '--method',
      'org.freedesktop.DBus.NameHasOwner',
      busName,
    ],
    [
      'dbus-send',
      '--session',
      '--print-reply=literal',
      '--dest=org.freedesktop.DBus',
      '/org/freedesktop/DBus',
      'org.freedesktop.DBus.NameHasOwner',
      'string:$busName',
    ],
  ];
  for (final args in attempts) {
    try {
      final result = await Process.run(args.first, args.sublist(1))
          .timeout(const Duration(seconds: 2));
      if (result.exitCode != 0) continue;
      return '${result.stdout}'.contains('true');
    } on ProcessException {
      // 该工具不存在，换下一个。
      continue;
    } catch (_) {
      // 超时等：按不可用处理，不再尝试。
      return false;
    }
  }
  return false;
}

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
/// Linux 上先探测 `org.freedesktop.secrets` 是否有 owner 才调用插件：
/// `flutter_secure_storage_linux 3.0.3` 在没有 keyring 的环境（CI 冒烟、
/// 无 D-Bus 会话的桌面）里会抛出未被捕获的 `LibsecretError` 直接终止进程，
/// 因此探测失败时这里**一次都不调用插件**，只抛
/// [AiCredentialStoreUnavailable] 让上层降级为仅本次运行有效。
///
/// 键名带 `apk_info_tool.ai_key.` 前缀，避免与其它应用或插件的条目混淆。
class SecureAiCredentialBackend implements AiCredentialBackend {
  SecureAiCredentialBackend({
    FlutterSecureStorage? storage,
    LinuxSecretServiceProbe? linuxSecretServiceProbe,
    bool? isLinux,
  })  : _storage = storage ??
            const FlutterSecureStorage(
              mOptions: MacOsOptions(
                usesDataProtectionKeychain: false,
                accessibility: KeychainAccessibility.first_unlock,
              ),
            ),
        _probe = linuxSecretServiceProbe ?? probeLinuxSecretService,
        _isLinux = isLinux ?? Platform.isLinux;

  static const String keyPrefix = 'apk_info_tool.ai_key.';

  final FlutterSecureStorage _storage;
  final LinuxSecretServiceProbe _probe;
  final bool _isLinux;
  Future<bool>? _available;

  String _key(String providerId) => '$keyPrefix$providerId';

  /// Linux 上确认 Secret Service 可用；探测只跑一次，结果缓存。
  Future<void> _ensureAvailable() async {
    if (!_isLinux) return;
    final available = await (_available ??= Future.sync(_probe).then(
      (value) => value,
      onError: (Object _) => false,
    ));
    if (!available) throw const AiCredentialStoreUnavailable();
  }

  @override
  Future<String?> read(String providerId) async {
    await _ensureAvailable();
    return _storage.read(key: _key(providerId));
  }

  @override
  Future<void> write(String providerId, String value) async {
    await _ensureAvailable();
    await _storage.write(key: _key(providerId), value: value);
  }

  @override
  Future<void> delete(String providerId) async {
    await _ensureAvailable();
    await _storage.delete(key: _key(providerId));
  }
}
