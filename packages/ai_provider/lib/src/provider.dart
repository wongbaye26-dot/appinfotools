import 'dart:async';
import 'dart:convert';

import 'retry.dart';
import 'transport.dart';
import 'types.dart';

/// 所有 Provider 的共同入口。实现方只做映射，不写业务判断。
abstract class AiProvider {
  String get name;

  String get model;

  Future<AiResponse> complete(AiRequest request, {AiCancellationToken? cancel});
}

/// 共享的「发请求 → 分类错误 → 解析 JSON → 计量/重试」骨架。
abstract class BaseAiProvider implements AiProvider {
  BaseAiProvider({
    required HttpTransport transport,
    required RetryPolicy retryPolicy,
  })  : _transport = transport,
        _retryPolicy = retryPolicy;

  final HttpTransport _transport;
  final RetryPolicy _retryPolicy;

  /// 子类给出目标 URL 与鉴权头（Key 只在这里出现，不写日志）。
  Uri endpointFor(AiRequest request);

  Map<String, String> headersFor(AiRequest request);

  Object bodyFor(AiRequest request);

  /// 从原始响应中取出文本、用量、requestId 与 finishReason。
  ParsedCompletion parse(HttpResult result);

  @override
  Future<AiResponse> complete(AiRequest request,
      {AiCancellationToken? cancel}) async {
    var attempt = 0;
    final started = DateTime.now();
    while (true) {
      attempt += 1;
      cancel?.throwIfCancelled();
      try {
        final result = await _transport.postJson(
          endpointFor(request),
          headers: headersFor(request),
          body: bodyFor(request),
          timeout: request.timeout,
          cancel: cancel,
        );
        if (result.statusCode >= 400) {
          throw _mapStatus(result);
        }
        final parsed = parse(result);
        Map<String, Object?>? json;
        if (request.jsonMode) {
          json = _decodeObject(parsed.text);
          if (json == null) {
            throw const AiException(AiErrorKind.invalidJson, '响应不是合法 JSON 对象');
          }
        }
        // Provider 不返回用量时给出本地估算并标记 estimated：
        // 宁可显示「约 X tokens」，也不要假装是真实计费数字。
        final usage = parsed.usage.totalTokens == null
            ? AiUsage(
                promptTokens: request.estimatedPromptTokens, estimated: true)
            : parsed.usage;
        return AiResponse(
          text: parsed.text,
          json: json,
          usage: usage,
          latency: DateTime.now().difference(started),
          providerRequestId: parsed.requestId,
          finishReason: parsed.finishReason,
        );
      } on AiException catch (error) {
        final retryable = error.retryable && attempt < _retryPolicy.maxAttempts;
        if (!retryable) rethrow;
        await Future<void>.delayed(
            _retryPolicy.delayFor(attempt, error.retryAfter));
      } on TimeoutException {
        if (attempt >= _retryPolicy.maxAttempts) {
          throw const AiException(AiErrorKind.timeout, '请求超时', retryable: true);
        }
        await Future<void>.delayed(_retryPolicy.delayFor(attempt, null));
      } on Object catch (error) {
        // 传输层的 SocketException 等：归类为网络错误，可重试。
        if (attempt >= _retryPolicy.maxAttempts) {
          throw AiException(AiErrorKind.network, '网络错误：$error',
              retryable: true);
        }
        await Future<void>.delayed(_retryPolicy.delayFor(attempt, null));
      }
    }
  }

  AiException _mapStatus(HttpResult result) {
    final status = result.statusCode;
    if (status == 401 || status == 403) {
      return AiException(AiErrorKind.auth, '鉴权失败（$status）', statusCode: status);
    }
    if (status >= 500) {
      return AiException(AiErrorKind.server, '服务端错误（$status）',
          retryable: true, statusCode: status);
    }
    return AiException(
        AiErrorKind.unknown, '请求失败（$status）：${_brief(result.body)}',
        statusCode: status);
  }

  static String _brief(String body) =>
      body.length <= 200 ? body : '${body.substring(0, 200)}…';

  static Map<String, Object?>? _decodeObject(String text) {
    try {
      final decoded = jsonDecode(text);
      return decoded is Map<String, Object?> ? decoded : null;
    } on FormatException {
      return null;
    }
  }
}

class ParsedCompletion {
  const ParsedCompletion({
    required this.text,
    required this.usage,
    this.requestId,
    this.finishReason,
  });

  final String text;
  final AiUsage usage;
  final String? requestId;
  final String? finishReason;
}
