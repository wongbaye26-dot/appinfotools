/// 与具体 Provider 无关的请求/响应类型。
library;

enum AiRole { system, user, assistant }

class AiMessage {
  const AiMessage(this.role, this.content);

  final AiRole role;
  final String content;

  Map<String, Object?> toJson() => {
        'role': role.name,
        'content': content,
      };
}

class AiRequest {
  AiRequest({
    required this.model,
    required this.messages,
    this.jsonMode = true,
    this.temperature,
    this.maxOutputTokens,
    this.timeout = const Duration(seconds: 90),
  }) : assert(messages.isNotEmpty, 'messages 不能为空');

  final String model;
  final List<AiMessage> messages;

  /// 大多数 Provider 支持强制 JSON 输出。关掉时调用方必须自己解析文本。
  final bool jsonMode;
  final double? temperature;
  final int? maxOutputTokens;
  final Duration timeout;

  /// 保守估算：4 字符≈1 token。Provider 返回真实用量时以返回值为准。
  int get estimatedPromptTokens {
    var chars = 0;
    for (final message in messages) {
      chars += message.content.length;
    }
    return (chars / 4).ceil();
  }
}

class AiUsage {
  const AiUsage({
    this.promptTokens,
    this.completionTokens,
    this.estimated = false,
  });

  final int? promptTokens;
  final int? completionTokens;

  /// true 表示数字是本地估算，不是 Provider 返回的真实用量。
  final bool estimated;

  int? get totalTokens {
    if (promptTokens == null && completionTokens == null) return null;
    return (promptTokens ?? 0) + (completionTokens ?? 0);
  }
}

class AiResponse {
  const AiResponse({
    required this.text,
    required this.latency,
    this.json,
    this.usage = const AiUsage(),
    this.providerRequestId,
    this.finishReason,
  });

  final String text;

  /// `jsonMode` 解析成功时的对象；解析失败为 null，由调用方决定是否拒收。
  final Map<String, Object?>? json;
  final AiUsage usage;
  final Duration latency;
  final String? providerRequestId;
  final String? finishReason;

  bool get truncated =>
      finishReason == 'length' || finishReason == 'MAX_TOKENS';
}

enum AiErrorKind {
  config,
  network,
  timeout,
  auth,
  rateLimited,
  server,
  invalidJson,
  cancelled,
  unknown,
}

class AiException implements Exception {
  const AiException(
    this.kind,
    this.message, {
    this.retryable = false,
    this.statusCode,
    this.retryAfter,
  });

  final AiErrorKind kind;
  final String message;
  final bool retryable;
  final int? statusCode;
  final Duration? retryAfter;

  @override
  String toString() => 'AiException(${kind.name}): $message';
}

/// 跨 Provider 的取消令牌。取消后不再发起请求，也不再回调。
class AiCancellationToken {
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() => _cancelled = true;

  void throwIfCancelled() {
    if (_cancelled) {
      throw const AiException(AiErrorKind.cancelled, '请求已取消', retryable: false);
    }
  }
}
