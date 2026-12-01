import 'package:ai_evidence/ai_evidence.dart';
import 'package:analysis_model/analysis_model.dart';
import 'package:test/test.dart';

void main() {
  test('调用方显式证据优先进入批次，不被预算裁掉', () {
    final item = EvidenceItem(
      id: 'dylib:Payload/Runner.app/injected.dylib',
      kind: EvidenceKind.nativeSymbol,
      summary: 'dylib injected.dylib: capabilities=[network]',
      payload: const {'path': 'Payload/Runner.app/injected.dylib'},
    );
    final package = const EvidencePackageBuilder().build(
      artifactId: 'sha256:demo',
      platform: 'ios',
      coverage: const AnalysisCoverage(),
      extraItems: [item],
    );
    expect(
      package.batches.expand((batch) => batch.items).map((e) => e.id),
      contains('dylib:Payload/Runner.app/injected.dylib'),
    );
  });
}
