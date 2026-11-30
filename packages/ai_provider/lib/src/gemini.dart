import 'dart:convert';

import 'provider.dart';
import 'retry.dart';
import 'transport.dart';
import 'types.dart';

class GeminiConfig {
  const GeminiConfig({
    required this.apiKey,
    required this.model,
    this.baseUrl = 'https://generativelanguage.googleapis.com',
    this.pathSuffix = ':generateContent',
    this.id = 'gemini',
    this.displayName = 'Gemini',
  });

  final String apiKey;
  final String model;
  final String baseUrl;
  final String pathSuffix;
  final String id;
  final String displayName;
}

/// Gemini 的请求体与 OpenAI 不同：system 指令单独一段，内容走 `contents/parts`。
class GeminiProvider extends BaseAiProvider {
  GeminiProvider(
    this.config, {
    required super.transport,
    super.retryPolicy = const RetryPolicy(),
  });

  final GeminiConfig config;

  @override
  String get name => config.displayName;

  @override
  String get model => config.model;

  @override
  Uri endpointFor(AiRequest request) {
    final base = config.baseUrl.endsWith('/')
        ? config.baseUrl.substring(0, config.baseUrl.length - 1)
        : config.baseUrl;
    // Key 放请求头而不是 query：URL 会进日志、代理与错误信息。
    return Uri.parse('$base/v1beta/models/${config.model}${config.pathSuffix}');
  }

  @override
  Map<String, String> headersFor(AiRequest request) => {
        'x-goog-api-key': config.apiKey,
      };

  @override
  Object bodyFor(AiRequest request) {
    final system = request.messages
        .where((m) => m.role == AiRole.system)
        .map((m) => m.content)
        .join('\n');
    final contents = [
      for (final m in request.messages)
        if (m.role != AiRole.system)
          {
            'role': m.role == AiRole.assistant ? 'model' : 'user',
            'parts': [
              {'text': m.content},
            ],
          },
    ];
    return {
      if (system.isNotEmpty)
        'systemInstruction': {
          'parts': [
            {'text': system}
          ]
        },
      'contents': contents,
      'generationConfig': {
        if (request.temperature != null) 'temperature': request.temperature,
        if (request.maxOutputTokens != null)
          'maxOutputTokens': request.maxOutputTokens,
        if (request.jsonMode) 'responseMimeType': 'application/json',
      },
    };
  }

  @override
  ParsedCompletion parse(HttpResult result) {
    final decoded = jsonDecode(result.body);
    if (decoded is! Map<String, Object?>) {
      throw const AiException(AiErrorKind.invalidJson, '响应不是 JSON 对象');
    }
    final candidates = decoded['candidates'];
    if (candidates is! List || candidates.isEmpty) {
      throw const AiException(
          AiErrorKind.invalidJson, '响应缺少 candidates（可能被安全策略拦截）');
    }
    final first = candidates.first;
    final content = first is Map ? first['content'] : null;
    final parts = content is Map ? content['parts'] : null;
    final buffer = StringBuffer();
    if (parts is List) {
      for (final part in parts) {
        if (part is Map && part['text'] is String) buffer.write(part['text']);
      }
    }
    final text = buffer.toString();
    if (text.isEmpty) {
      throw const AiException(AiErrorKind.invalidJson, '响应内容为空');
    }
    final usage = decoded['usageMetadata'];
    return ParsedCompletion(
      text: text,
      usage: AiUsage(
        promptTokens: usage is Map ? usage['promptTokenCount'] as int? : null,
        completionTokens:
            usage is Map ? usage['candidatesTokenCount'] as int? : null,
      ),
      requestId: decoded['responseId'] as String?,
      finishReason: first is Map ? first['finishReason'] as String? : null,
    );
  }
}
