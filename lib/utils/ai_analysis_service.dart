import 'package:ai_analysis/ai_analysis.dart';
import 'package:ai_evidence/ai_evidence.dart';
import 'package:ai_provider/ai_provider.dart';
import 'package:analysis_model/analysis_model.dart';

import '../models/ai/ai_provider_settings.dart';
import '../models/analysis/package_analysis_result.dart';

/// 把「配置 + 会话 Key」与「解析结果」接起来的一层。
///
/// 这层只做三件事：解析 Provider、取证、调编排器。判定逻辑全在
/// `packages/ai_analysis` 里 —— 界面层不再复制一套规则，否则 GUI 与
/// CLI/测试会给出不同结论。
class AiAnalysisService {
  AiAnalysisService({
    required this.settings,
    required this.apiKey,
    AiProvider? provider,
  }) : _provider = provider ?? settings.buildProvider(apiKey);

  final AiProviderSettings settings;
  final String? apiKey;
  final AiProvider? _provider;

  bool get isConfigured => _provider != null;

  /// 单包研判。
  ///
  /// 证据来源：安全发现、网络线索、工件清单。密钥不进证据包，只以脱敏值 +
  /// 哈希出现（由 `ai_evidence` 保证）。
  Future<AiAnalysisResult> analyzeSingle(
    PackageAnalysisResult result, {
    List<SecretMatch> secrets = const [],
  }) async {
    final provider = _requireProvider();
    final security = result.security;
    final coverage = security?.coverage ?? const AnalysisCoverage();
    final artifacts = security?.artifacts?.entries ?? const <ArtifactEntry>[];
    final artifactId = result.sha256.value ??
        'sha256:${result.fileName.value ?? 'unknown'}';
    final package = const EvidencePackageBuilder().build(
      artifactId: artifactId,
      platform: result.platform.name,
      coverage: coverage,
      security: security,
      secrets: secrets,
      artifacts: artifacts,
      hardened: result.android?.hardeningHints.isNotEmpty ?? false,
    );
    return AiAnalysisOrchestrator(provider: provider).analyze(
      package: package,
      engineVersion: security?.engineVersion ?? 'unknown',
      rulesVersion: security?.rulesVersion ?? 'unknown',
    );
  }

  /// 双包研判。base = 原包，target = 对比对象（加固包 / 重签名包）。
  Future<AiAnalysisResult> analyzeDiff({
    required PackageAnalysisResult base,
    required PackageAnalysisResult target,
    required PackageDiff diff,
  }) async {
    final provider = _requireProvider();
    final security = target.security;
    final coverage = security?.coverage ?? const AnalysisCoverage();
    final baseId = base.sha256.value ?? 'sha256:${base.fileName.value}';
    final targetId = target.sha256.value ?? 'sha256:${target.fileName.value}';
    final evidence = DiffEvidenceBuilder()
        .packageOf(
          diff,
          baseArtifactId: baseId,
          targetArtifactId: targetId,
          coverage: coverage,
          platform: target.platform == PackagePlatform.ios ? 'ios' : 'android',
          targetHardened: target.android?.hardeningHints.isNotEmpty ?? false,
        );
    return AiAnalysisOrchestrator(
      provider: provider,
      mode: AiAnalysisMode.diff,
      comparison: AiComparison(
        baseArtifactId: baseId,
        targetArtifactId: targetId,
        baseLabel: base.appName.value ?? base.fileName.value ?? 'base',
        targetLabel: target.appName.value ?? target.fileName.value ?? 'target',
      ),
    ).analyze(
      package: evidence,
      engineVersion: security?.engineVersion ?? 'unknown',
      rulesVersion: security?.rulesVersion ?? 'unknown',
    );
  }

  AiProvider _requireProvider() {
    final provider = _provider;
    if (provider == null) {
      throw const AiAnalysisException(
        'provider_error',
        'AI provider is not configured (missing API key)',
      );
    }
    return provider;
  }
}
