/// AI 研判的 Provider 配置（**不含 API Key**）。
///
/// Key 由 `AiSessionCredentials` 管理：内存缓存 + 系统钥匙串持久化
/// （macOS Keychain / Windows Credential Manager / Linux Secret Service），
/// 不写 SharedPreferences / 配置文件，也不进日志与报告。
/// 钥匙串不可用时（插件缺失、Linux 没有 keyring、权限被拒）自动降级为
/// 仅本次运行有效，由设置页把这条限制原样告诉用户。
library;

import 'dart:async';
import 'dart:convert';

import 'package:ai_provider/ai_provider.dart';

import '../../config.dart';

/// 支持的 Provider 种类。
enum AiProviderKind {
  openai,
  deepseek,
  gemini,
  compatible;

  String get id => name;

  static AiProviderKind fromId(String? id) => AiProviderKind.values
      .firstWhere((k) => k.id == id, orElse: () => AiProviderKind.deepseek);
}

/// 一种 Provider 的默认端点与默认模型。
///
/// 只给「已经公开且稳定」的值；用户改了模型名不会被覆盖 —— 设置页读取的是
/// 场景里保存的值，默认值只用于首次创建。
class AiProviderDefaults {
  const AiProviderDefaults(this.baseUrl, this.model);

  final String baseUrl;
  final String model;

  static AiProviderDefaults of(AiProviderKind kind) => switch (kind) {
        AiProviderKind.openai =>
          const AiProviderDefaults('https://api.openai.com/v1', 'gpt-4o-mini'),
        AiProviderKind.deepseek => const AiProviderDefaults(
            'https://api.deepseek.com/v1', 'deepseek-chat'),
        AiProviderKind.gemini => const AiProviderDefaults(
            'https://generativelanguage.googleapis.com', 'gemini-2.0-flash'),
        AiProviderKind.compatible =>
          const AiProviderDefaults('https://example.com/v1', 'model-name'),
      };
}

/// 持久化的 Provider 配置。
class AiProviderSettings {
  const AiProviderSettings({
    required this.kind,
    required this.baseUrl,
    required this.model,
  });

  final AiProviderKind kind;
  final String baseUrl;
  final String model;

  /// 从持久化配置读取（Key 不在其中）。
  static AiProviderSettings load() {
    final raw = Config.aiProviderJson.value;
    if (raw.trim().isEmpty) return defaults();
    try {
      return fromJson(jsonDecode(raw));
    } catch (_) {
      // 配置损坏就回默认值：研判按钮仍可用，用户重新选一次即可。
      return defaults();
    }
  }

  static AiProviderSettings defaults() {
    const kind = AiProviderKind.deepseek;
    final d = AiProviderDefaults.of(kind);
    return AiProviderSettings(kind: kind, baseUrl: d.baseUrl, model: d.model);
  }

  AiProviderSettings copyWith({
    AiProviderKind? kind,
    String? baseUrl,
    String? model,
  }) =>
      AiProviderSettings(
        kind: kind ?? this.kind,
        baseUrl: baseUrl ?? this.baseUrl,
        model: model ?? this.model,
      );

  Map<String, Object?> toJson() => {
        'kind': kind.id,
        'baseUrl': baseUrl,
        'model': model,
      };

  static AiProviderSettings fromJson(Object? json) {
    if (json is! Map) return defaults();
    final kind = AiProviderKind.fromId(json['kind'] as String?);
    final d = AiProviderDefaults.of(kind);
    return AiProviderSettings(
      kind: kind,
      baseUrl: (json['baseUrl'] as String?)?.trim().isNotEmpty == true
          ? json['baseUrl'] as String
          : d.baseUrl,
      model: (json['model'] as String?)?.trim().isNotEmpty == true
          ? json['model'] as String
          : d.model,
    );
  }

  /// 用会话里的 Key 构造一个真正的 Provider。
  ///
  /// Key 为空时返回 null 而不是抛错：设置页需要能表达「还没配好」，
  /// 由调用方决定是提示还是禁用按钮。
  AiProvider? buildProvider(String? apiKey) {
    final key = apiKey?.trim() ?? '';
    if (key.isEmpty) return null;
    final transport = IoHttpTransport();
    if (kind == AiProviderKind.gemini) {
      return GeminiProvider(
        GeminiConfig(apiKey: key, model: model, baseUrl: baseUrl),
        transport: transport,
      );
    }
    return OpenAiCompatibleProvider(
      OpenAiCompatibleConfig(
        id: kind.id,
        displayName: _displayName(kind),
        baseUrl: baseUrl,
        apiKey: key,
        model: model,
      ),
      transport: transport,
    );
  }

  static String _displayName(AiProviderKind kind) => switch (kind) {
        AiProviderKind.openai => 'OpenAI',
        AiProviderKind.deepseek => 'DeepSeek',
        AiProviderKind.gemini => 'Gemini',
        AiProviderKind.compatible => 'OpenAI-compatible',
      };
}

/// 凭据持久化后端（系统钥匙串）。
///
/// 抽成接口是为了让测试注入内存实现；应用默认使用
/// `SecureAiCredentialBackend`（`lib/utils/ai_credential_backend.dart`）。
abstract class AiCredentialBackend {
  Future<String?> read(String providerId);
  Future<void> write(String providerId, String value);
  Future<void> delete(String providerId);
}

/// AI 服务商的 API Key 存储：内存缓存 + 系统钥匙串持久化。
///
/// 读取是同步的（界面与研判流程都按同步读），持久化在后端完成：
/// - 启动时 [load] 从系统钥匙串读回各服务商的 Key；
/// - [put] / [clear] 同时更新内存与钥匙串；
/// - 钥匙串不可用时不抛异常，降级为仅本次运行有效，并通过 [persistent]
///   告诉界面（设置页据此显示「仅本次运行有效」）。
///
/// **不要**把 Key 写进日志、异常文案或 SharedPreferences。
class AiSessionCredentials {
  AiSessionCredentials._();

  static final AiSessionCredentials instance = AiSessionCredentials._();

  final Map<String, String> _keys = {};
  AiCredentialBackend? _backend;
  bool _persistent = false;
  bool _loaded = false;
  bool _loading = false;

  /// 是否已经完成（或尝试过）从钥匙串加载。
  bool get loaded => _loaded;

  /// 最近一次与钥匙串交互是否成功；`false` 表示当前只有内存副本。
  bool get persistent => _persistent;

  /// 挂接持久化后端；传 `null` 可断开（测试用）。会重置加载状态。
  void attachBackend(AiCredentialBackend? backend) {
    _backend = backend;
    _persistent = false;
    _loaded = false;
  }

  /// 从系统钥匙串读回所有服务商的 Key（幂等）。
  ///
  /// 单个服务商读取失败不影响其它服务商；整体超时 4 秒，避免 Linux 没有
  /// keyring 时卡住启动流程。失败时 `persistent` 为 `false`。
  Future<void> load() async {
    final backend = _backend;
    if (backend == null || _loading || _loaded) return;
    _loading = true;
    try {
      final ids =
          AiProviderKind.values.map((k) => k.id).toList(growable: false);
      var ok = true;
      final reads = await Future.wait<String?>([
        for (final id in ids)
          backend.read(id).catchError((Object _) {
            ok = false;
            return null;
          }),
      ]).timeout(const Duration(seconds: 4), onTimeout: () {
        ok = false;
        return List<String?>.filled(ids.length, null);
      });
      for (var i = 0; i < ids.length; i++) {
        final value = reads[i];
        if (value != null && value.isNotEmpty) _keys[ids[i]] = value;
      }
      _persistent = ok;
    } catch (_) {
      _persistent = false;
    } finally {
      _loading = false;
      _loaded = true;
    }
  }

  /// 写入 Key：内存立即生效，同时尽力写入系统钥匙串。
  Future<void> put(String providerId, String key) async {
    _keys[providerId] = key;
    final backend = _backend;
    if (backend == null) return;
    try {
      await backend.write(providerId, key).timeout(const Duration(seconds: 4));
      _persistent = true;
    } catch (_) {
      _persistent = false;
    }
    _loaded = true;
  }

  /// 清除 Key：内存与系统钥匙串一起删。
  Future<void> clear(String providerId) async {
    _keys.remove(providerId);
    final backend = _backend;
    if (backend == null) return;
    try {
      await backend.delete(providerId).timeout(const Duration(seconds: 4));
      _persistent = true;
    } catch (_) {
      _persistent = false;
    }
  }

  String? read(String providerId) => _keys[providerId];

  bool has(String providerId) => (_keys[providerId] ?? '').trim().isNotEmpty;
}
