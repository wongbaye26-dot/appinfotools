import 'package:ai_analysis/ai_analysis.dart';
import 'package:ai_provider/ai_provider.dart';
import 'package:apk_info_tool/models/ai/ai_provider_settings.dart';
import 'package:apk_info_tool/models/analysis/package_analysis_result.dart';
import 'package:apk_info_tool/utils/ai_analysis_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingProvider implements AiProvider {
  int calls = 0;

  @override
  String get name => 'fake';

  @override
  String get model => 'fake-model';

  @override
  Future<AiResponse> complete(AiRequest request,
      {AiCancellationToken? cancel}) async {
    calls += 1;
    return const AiResponse(
      text: '{"families":[]}',
      json: {'families': []},
      latency: Duration(milliseconds: 1),
      finishReason: 'stop',
    );
  }
}

void main() {
  test('没有 Key 时拒绝运行，不发请求', () async {
    final service = AiAnalysisService(
      settings: AiProviderSettings.defaults(),
      apiKey: null,
    );
    expect(service.isConfigured, isFalse);
    await expectLater(
      service.analyzeSingle(const PackageAnalysisResult()),
      throwsA(isA<AiAnalysisException>()
          .having((e) => e.code, 'code', 'provider_error')),
    );
  });

  test('证据不足时返回拒绝结果，且不调用 Provider', () async {
    final provider = _RecordingProvider();
    final service = AiAnalysisService(
      settings: AiProviderSettings.defaults(),
      apiKey: 'sk-test',
      provider: provider,
    );
    final result =
        await service.analyzeSingle(const PackageAnalysisResult());
    expect(result.refusal, isNotNull);
    expect(result.refusal!.code, 'evidence_insufficient');
    expect(provider.calls, 0);
  });
}
