import 'dart:convert';

import 'provider.dart';
import 'retry.dart';
import 'transport.dart';
import 'types.dart';

class OpenAiCompatibleConfig {
  const OpenAiCompatibleConfig({
    required this.id,
    required this.displayName,
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    this.extraHeaders = const {},
    this.path = '/chat/completions',
  });

  /// 稳定 id（用于凭据库与设置页），例如 `openai`、`deepseek`。
  final String id;
  final String displayName;

  /// 已包含版本段，例如 `https://api.deepseek.com/v1`。
  final String baseUrl;
  final String apiKey;
  final String model;
  final Map<String, String> extraHeaders;
  final String path;
}

/// OpenAI / DeepSeek / 通义千问兼容模式 / 任意兼容端点。
class OpenAiCompatibleProvider extends BaseAiProvider {
  OpenAiCompatibleProvider(
    this.config, {
    required super.transport,
    super.retryPolicy = const RetryPolicy(),
  });

  final OpenAiCompatibleConfig config;

  @override
  String get name => config.displayName;

  @override
  String get model => config.model;

  @override
  Uri endpointFor(AiRequest request) {
    final base = config.baseUrl.endsWith('/')
        ? config.baseUrl.substring(0, config.baseUrl.length - 1)
        : config.baseUrl;
    return Uri.parse('$base${config.path}');
  }

  @override
  Map<String, String> headersFor(AiRequest request) => {
        'Authorization': 'Bearer ${config.apiKey}',
        ...config.extraHeaders,
      };

  @override
  Object bodyFor(AiRequest request) {
    final body = <String, Object?>{
      'model': request.model,
      'messages': [for (final m in request.messages) m.toJson()],
    };
    if (request.temperature != null) {
      body['temperature'] = request.temperature;
    }
    if (request.maxOutputTokens != null) {
      body['max_tokens'] = request.maxOutputTokens;
    }
    if (request.jsonMode) {
      body['response_format'] = {'type': 'json_object'};
    }
    return body;
  }

  @override
  ParsedCompletion parse(HttpResult result) {
    final decoded = jsonDecode(result.body);
    if (decoded is! Map<String, Object?>) {
      throw const AiException(AiErrorKind.invalidJson, '响应不是 JSON 对象');
    }
    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty) {
      throw const AiException(AiErrorKind.invalidJson, '响应缺少 choices');
    }
    final first = choices.first;
    final message = first is Map ? first['message'] : null;
    final content = message is Map ? message['content'] : null;
    final text = content is String ? content : '';
    if (text.isEmpty) {
      throw const AiException(AiErrorKind.invalidJson, '响应内容为空');
    }
    final usage = decoded['usage'];
    return ParsedCompletion(
      text: text,
      usage: AiUsage(
        promptTokens: usage is Map ? usage['prompt_tokens'] as int? : null,
        completionTokens:
            usage is Map ? usage['completion_tokens'] as int? : null,
      ),
      requestId: decoded['id'] as String?,
      finishReason: first is Map ? first['finish_reason'] as String? : null,
    );
  }
}
