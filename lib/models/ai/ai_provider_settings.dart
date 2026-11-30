/// AI 研判的 Provider 配置（**不含 API Key**）。
///
/// Key 只存在内存里（`AiSessionCredentials`），不写 SharedPreferences：
/// - 明文写盘等于把凭据留在用户磁盘上，而本项目没有系统钥匙串依赖；
/// - 本阶段（Stage 7）的取舍是「每次启动重输」而不是「静默持久化」。
/// 设置页必须把这条限制原样告诉用户。
library;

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

/// 本次运行的 Key（只存在内存）。
///
/// 故意用可变单例：设置页写入、研判对话框读取，重启即失效。
class AiSessionCredentials {
  AiSessionCredentials._();

  static final AiSessionCredentials instance = AiSessionCredentials._();
  static final Map<String, String> _keys = {};

  void put(String providerId, String key) => _keys[providerId] = key;

  String? read(String providerId) => _keys[providerId];

  void clear(String providerId) => _keys.remove(providerId);

  bool has(String providerId) => (_keys[providerId] ?? '').trim().isNotEmpty;
}
