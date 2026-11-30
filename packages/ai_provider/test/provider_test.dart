import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_provider/ai_provider.dart';
import 'package:test/test.dart';

class _MockServer {
  _MockServer(this.handler);

  final Future<void> Function(HttpRequest request) handler;
  late HttpServer _server;
  final List<Map<String, Object?>> requests = [];

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      final text = await utf8.decoder.bind(request).join();
      requests.add({
        'path': request.uri.toString(),
        'headers': {
          for (final h in request.headers.toString().split('\r\n')) h
        },
        'authorization': request.headers.value('authorization'),
        'googleKey': request.headers.value('x-goog-api-key'),
        'body': text,
      });
      await handler(request);
    });
  }

  String get baseUrl => 'http://127.0.0.1:${_server.port}';

  Future<void> stop() => _server.close(force: true);
}

Future<void> _json(HttpRequest request, int status, Object body,
    {Map<String, String>? headers}) async {
  request.response.statusCode = status;
  headers?.forEach(request.response.headers.set);
  request.response.write(jsonEncode(body));
  await request.response.close();
}

Map<String, Object?> _openAiBody(String text, {String finish = 'stop'}) => {
      'id': 'chatcmpl-1',
      'choices': [
        {
          'message': {'role': 'assistant', 'content': text},
          'finish_reason': finish,
        },
      ],
      'usage': {'prompt_tokens': 11, 'completion_tokens': 7},
    };

AiRequest _request(
        {bool jsonMode = true,
        Duration timeout = const Duration(seconds: 5)}) =>
    AiRequest(
      model: 'test-model',
      jsonMode: jsonMode,
      timeout: timeout,
      messages: const [
        AiMessage(AiRole.system, 'system rules'),
        AiMessage(AiRole.user, 'analyze this'),
      ],
    );

void main() {
  group('OpenAI 兼容', () {
    late _MockServer server;
    late OpenAiCompatibleProvider provider;

    setUp(() async {
      server = _MockServer(
          (request) => _json(request, 200, _openAiBody('{"ok":true}')));
      await server.start();
      provider = OpenAiCompatibleProvider(
        OpenAiCompatibleConfig(
          id: 'test',
          displayName: 'Test',
          baseUrl: server.baseUrl,
          apiKey: 'sk-test-1234567890',
          model: 'test-model',
        ),
        transport: IoHttpTransport(),
      );
    });

    tearDown(() => server.stop());

    test('发送鉴权头与请求体，解析 JSON 与用量', () async {
      final response = await provider.complete(_request());
      expect(response.json, {'ok': true});
      expect(response.usage.promptTokens, 11);
      expect(response.usage.completionTokens, 7);
      expect(response.truncated, isFalse);
      final sent = server.requests.single;
      expect(sent['authorization'], 'Bearer sk-test-1234567890');
      final body = jsonDecode(sent['body']! as String) as Map<String, Object?>;
      expect(body['model'], 'test-model');
      expect(body['response_format'], {'type': 'json_object'});
      expect((body['messages']! as List).length, 2);
    });

    test('finish_reason=length 标记截断', () async {
      await server.stop();
      server = _MockServer((request) =>
          _json(request, 200, _openAiBody('{"ok":true}', finish: 'length')));
      await server.start();
      provider = OpenAiCompatibleProvider(
        OpenAiCompatibleConfig(
          id: 'test',
          displayName: 'Test',
          baseUrl: server.baseUrl,
          apiKey: 'sk-test-1234567890',
          model: 'test-model',
        ),
        transport: IoHttpTransport(),
      );
      final response = await provider.complete(_request());
      expect(response.truncated, isTrue);
    });
  });

  group('错误与重试', () {
    test('401 直接失败且不重试', () async {
      var calls = 0;
      final server = _MockServer((request) {
        calls++;
        return _json(request, 401, {'error': 'bad key'});
      });
      await server.start();
      final provider = OpenAiCompatibleProvider(
        OpenAiCompatibleConfig(
          id: 't',
          displayName: 'T',
          baseUrl: server.baseUrl,
          apiKey: 'k',
          model: 'm',
        ),
        transport: IoHttpTransport(),
      );
      await expectLater(
        provider.complete(_request()),
        throwsA(
            isA<AiException>().having((e) => e.kind, 'kind', AiErrorKind.auth)),
      );
      expect(calls, 1);
      await server.stop();
    });

    test('500 重试后成功', () async {
      var calls = 0;
      final server = _MockServer((request) {
        calls++;
        if (calls == 1) return _json(request, 500, {'error': 'boom'});
        return _json(request, 200, _openAiBody('{"ok":true}'));
      });
      await server.start();
      final provider = OpenAiCompatibleProvider(
        OpenAiCompatibleConfig(
          id: 't',
          displayName: 'T',
          baseUrl: server.baseUrl,
          apiKey: 'k',
          model: 'm',
        ),
        transport: IoHttpTransport(),
        retryPolicy:
            const RetryPolicy(maxAttempts: 3, baseDelay: Duration.zero),
      );
      final response = await provider.complete(_request());
      expect(response.json, {'ok': true});
      expect(calls, 2);
      await server.stop();
    });

    test('429 读取 Retry-After 后重试', () async {
      var calls = 0;
      final server = _MockServer((request) {
        calls++;
        if (calls == 1) {
          return _json(request, 429, {'error': 'slow down'},
              headers: {'retry-after': '0'});
        }
        return _json(request, 200, _openAiBody('{"ok":true}'));
      });
      await server.start();
      final provider = OpenAiCompatibleProvider(
        OpenAiCompatibleConfig(
          id: 't',
          displayName: 'T',
          baseUrl: server.baseUrl,
          apiKey: 'k',
          model: 'm',
        ),
        transport: IoHttpTransport(),
        retryPolicy:
            const RetryPolicy(maxAttempts: 3, baseDelay: Duration.zero),
      );
      await provider.complete(_request());
      expect(calls, 2);
      await server.stop();
    });

    test('超时抛出 timeout', () async {
      final server = _MockServer((request) async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        await _json(request, 200, _openAiBody('{"ok":true}'));
      });
      await server.start();
      final provider = OpenAiCompatibleProvider(
        OpenAiCompatibleConfig(
          id: 't',
          displayName: 'T',
          baseUrl: server.baseUrl,
          apiKey: 'k',
          model: 'm',
        ),
        transport: IoHttpTransport(),
        retryPolicy: const RetryPolicy(maxAttempts: 1),
      );
      await expectLater(
        provider.complete(_request(timeout: const Duration(milliseconds: 50))),
        throwsA(isA<AiException>()
            .having((e) => e.kind, 'kind', AiErrorKind.timeout)),
      );
      await server.stop();
    });

    test('jsonMode 下非 JSON 文本被拒', () async {
      final server = _MockServer(
          (request) => _json(request, 200, _openAiBody('not json')));
      await server.start();
      final provider = OpenAiCompatibleProvider(
        OpenAiCompatibleConfig(
          id: 't',
          displayName: 'T',
          baseUrl: server.baseUrl,
          apiKey: 'k',
          model: 'm',
        ),
        transport: IoHttpTransport(),
      );
      await expectLater(
        provider.complete(_request()),
        throwsA(isA<AiException>()
            .having((e) => e.kind, 'kind', AiErrorKind.invalidJson)),
      );
      await server.stop();
    });
  });

  group('Gemini', () {
    test('Key 走请求头、body 结构正确', () async {
      final server = _MockServer((request) {
        return _json(request, 200, {
          'responseId': 'resp-1',
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': '{"ok":true}'},
                ],
              },
              'finishReason': 'STOP',
            },
          ],
          'usageMetadata': {'promptTokenCount': 9, 'candidatesTokenCount': 4},
        });
      });
      await server.start();
      final provider = GeminiProvider(
        GeminiConfig(
            apiKey: 'AIza-test', model: 'gemini-test', baseUrl: server.baseUrl),
        transport: IoHttpTransport(),
      );
      final response = await provider.complete(_request());
      expect(response.json, {'ok': true});
      expect(response.usage.totalTokens, 13);
      final sent = server.requests.single;
      expect(sent['googleKey'], 'AIza-test');
      expect(sent['path'], isNot(contains('AIza')));
      final body = jsonDecode(sent['body']! as String) as Map<String, Object?>;
      expect(body['systemInstruction'], isNotNull);
      expect((body['contents']! as List).length, 1);
      await server.stop();
    });
  });

  group('取消与脱敏', () {
    test('取消后不发请求', () async {
      var calls = 0;
      final server = _MockServer((request) {
        calls++;
        return _json(request, 200, _openAiBody('{"ok":true}'));
      });
      await server.start();
      final provider = OpenAiCompatibleProvider(
        OpenAiCompatibleConfig(
          id: 't',
          displayName: 'T',
          baseUrl: server.baseUrl,
          apiKey: 'k',
          model: 'm',
        ),
        transport: IoHttpTransport(),
      );
      final cancel = AiCancellationToken()..cancel();
      await expectLater(
        provider.complete(_request(), cancel: cancel),
        throwsA(isA<AiException>()
            .having((e) => e.kind, 'kind', AiErrorKind.cancelled)),
      );
      expect(calls, 0);
      await server.stop();
    });

    test('脱敏覆盖常见 Key 形态', () {
      expect(
          redactForLog('key sk-abcdefgh12345678'), isNot(contains('abcdefgh')));
      expect(redactForLog('Authorization: Bearer abc.def.ghi'),
          isNot(contains('abc.def')));
      expect(redactForLog('api_key=supersecretvalue'),
          isNot(contains('supersecretvalue')));
      expect(
        redactForLog(
            '-----BEGIN PRIVATE KEY-----\nMIIabc\n-----END PRIVATE KEY-----'),
        '***PRIVATE KEY***',
      );
    });

    test('内存凭据存储可读可删', () async {
      final store = MemoryCredentialStore();
      await store.write('openai', 'sk-x');
      expect(await store.read('openai'), 'sk-x');
      await store.delete('openai');
      expect(await store.read('openai'), isNull);
    });
  });
}
