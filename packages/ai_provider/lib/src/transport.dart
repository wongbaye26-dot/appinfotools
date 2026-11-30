import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'types.dart';

class HttpResult {
  const HttpResult(this.statusCode, this.body, this.headers);

  final int statusCode;
  final String body;
  final Map<String, String> headers;
}

/// 抽象出传输层，测试可以用本地 HttpServer 或假实现，而不必 mock 整个 Provider。
abstract class HttpTransport {
  Future<HttpResult> postJson(
    Uri uri, {
    required Map<String, String> headers,
    required Object body,
    required Duration timeout,
    AiCancellationToken? cancel,
  });
}

/// `dart:io` 薄封装。理由：不引入第三方 HTTP 包，连接/超时/取消都能自己审计；
/// 代价是要自己处理重定向与 gzip（这里都关闭/交给 HttpClient 默认值）。
class IoHttpTransport implements HttpTransport {
  IoHttpTransport({HttpClient? client}) : _client = client ?? HttpClient() {
    _client.connectionTimeout = const Duration(seconds: 20);
  }

  final HttpClient _client;

  @override
  Future<HttpResult> postJson(
    Uri uri, {
    required Map<String, String> headers,
    required Object body,
    required Duration timeout,
    AiCancellationToken? cancel,
  }) async {
    cancel?.throwIfCancelled();
    final request = await _client.postUrl(uri).timeout(
          timeout,
          onTimeout: () => throw const AiException(
            AiErrorKind.timeout,
            '建立连接超时',
            retryable: true,
          ),
        );
    request.headers.contentType = ContentType.json;
    headers.forEach(request.headers.set);
    request.add(utf8.encode(jsonEncode(body)));

    final response = await request.close().timeout(
      timeout,
      onTimeout: () {
        request.abort();
        throw const AiException(AiErrorKind.timeout, '等待响应超时', retryable: true);
      },
    );
    final text = await response.transform(utf8.decoder).join().timeout(
          timeout,
          onTimeout: () => throw const AiException(
              AiErrorKind.timeout, '读取响应超时',
              retryable: true),
        );
    final map = <String, String>{};
    response.headers.forEach((name, values) {
      map[name.toLowerCase()] = values.join(',');
    });
    if (response.statusCode == 429) {
      throw AiException(
        AiErrorKind.rateLimited,
        '触发限流',
        retryable: true,
        statusCode: 429,
        retryAfter: _parseRetryAfter(map['retry-after']),
      );
    }
    return HttpResult(response.statusCode, text, map);
  }

  static Duration? _parseRetryAfter(String? value) {
    if (value == null) return null;
    final seconds = int.tryParse(value.trim());
    return seconds == null ? null : Duration(seconds: seconds);
  }
}
