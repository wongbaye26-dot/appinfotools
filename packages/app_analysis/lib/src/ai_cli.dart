import 'dart:convert';
import 'dart:io';

import 'package:ai_analysis/ai_analysis.dart';
import 'package:ai_evidence/ai_evidence.dart';
import 'package:ai_provider/ai_provider.dart';
import 'package:analysis_model/analysis_model.dart';

import 'pipeline.dart';

/// CLI 的 AI 研判入口。
///
/// 与 GUI 的关系：复用同一套证据打包、编排与报告文本（都在纯 Dart 包里），
/// 但**不**复用 Flutter 的对话框与文案。CLI 的输出要能被脚本消费，所以这里
/// 只写稳定标识与原始英文摘要。
class AiCli {
  const AiCli._();

  /// 从 `appinfotool.cli.v1` 的 JSON 构造证据包。
  ///
  /// 直接读 JSON 而不是复用 GUI 的 `PackageAnalysisResult`：无头模式没有那条
  /// 对象链，为了「看起来统一」去伪造一个有损转换，证据 id 与覆盖状态反而
  /// 会对不上。字段映射逐条写在下面，缺字段就跳过而不是补默认值。
  static EvidencePackage buildEvidence(Map<String, dynamic> json) {
    final artifact = (json['inputArtifact'] as Map?)?.cast<String, dynamic>();
    final artifactId =
        (artifact?['sha256'] as String?) ??
        (artifact?['fileName'] as String?) ??
        'unknown';
    final platform = (artifact?['platform'] as String?) ?? 'android';

    final coverage = coverageOf(json);
    final candidates = <EvidenceItem>[
      ..._secretItems(json),
      ..._findingItems(json),
      ..._networkItems(json),
      ..._artifactItems(json),
    ];
    return const EvidencePackageBuilder().packCandidates(
      artifactId: artifactId,
      platform: platform,
      coverage: coverage,
      candidates: candidates,
    );
  }

  /// 把 CLI JSON 里的覆盖状态映射回模型；认不出的状态直接跳过。
  static AnalysisCoverage coverageOf(Map<String, dynamic> json) {
    final raw = json['coverage'];
    final entries = raw is Map ? raw['entries'] : null;
    if (entries is! List) return const AnalysisCoverage();
    final out = <CoverageEntry>[];
    for (final entry in entries) {
      if (entry is! Map) continue;
      final id = entry['id'];
      final status = entry['status'];
      if (id is! String || status is! String) continue;
      CoverageStatus? coverageStatus;
      for (final value in CoverageStatus.values) {
        if (value.name == status) coverageStatus = value;
      }
      if (coverageStatus == null) continue;
      out.add(
        CoverageEntry(
          id: id,
          status: coverageStatus,
          covered: entry['covered'] as int?,
          limit: entry['limit'] as int?,
        ),
      );
    }
    return AnalysisCoverage(entries: out);
  }

  static Iterable<EvidenceItem> _secretItems(Map<String, dynamic> json) sync* {
    final secrets = json['secrets'];
    final matches = secrets is Map ? secrets['matches'] : null;
    if (matches is! List) return;
    var index = 0;
    for (final match in matches) {
      if (match is! Map) continue;
      index += 1;
      // 只带脱敏值与哈希：CLI 的报告里也没有明文，别在这里重新引入。
      yield EvidenceItem(
        id: 'ev_cli_secret_$index',
        kind: EvidenceKind.secret,
        level: RedactionLevel.sensitive,
        summary: '${match['kind']} at ${match['path']}',
        payload: {
          'kind': match['kind'],
          'path': match['path'],
          'line': match['line'],
          'redacted': match['redactedValue'] ?? match['valueMasked'],
          'sha256': match['valueSha256'],
        },
      );
    }
  }

  static Iterable<EvidenceItem> _findingItems(Map<String, dynamic> json) sync* {
    final findings = json['findings'];
    if (findings is! List) return;
    var index = 0;
    for (final finding in findings) {
      if (finding is! Map) continue;
      index += 1;
      yield EvidenceItem(
        id: 'ev_cli_finding_$index',
        kind: EvidenceKind.other,
        level: RedactionLevel.internal,
        summary: '${finding['ruleId']}: ${finding['title']}',
        payload: {
          'ruleId': finding['ruleId'],
          'category': finding['category'],
          'severity': finding['severity'],
          'confidence': finding['confidence'],
          'description': finding['description'],
        },
      );
    }
  }

  static Iterable<EvidenceItem> _networkItems(Map<String, dynamic> json) sync* {
    final network = json['network'];
    final clues = network is Map ? network['clues'] : null;
    if (clues is! List) return;
    var index = 0;
    for (final clue in clues) {
      if (clue is! Map) continue;
      index += 1;
      yield EvidenceItem(
        id: 'ev_cli_network_$index',
        kind: EvidenceKind.network,
        level: RedactionLevel.public,
        summary: '${clue['kind']}: ${clue['value']}',
        payload: {
          'kind': clue['kind'],
          'value': clue['value'],
          'context': clue['context'],
        },
      );
    }
  }

  static Iterable<EvidenceItem> _artifactItems(
    Map<String, dynamic> json,
  ) sync* {
    final security = json['security'];
    final artifacts = security is Map ? security['artifacts'] : null;
    final entries = artifacts is Map ? artifacts['entries'] : null;
    if (entries is! List || entries.isEmpty) return;
    // 清单只给一条汇总：逐文件进证据会挤掉凭据与规则证据，而清单本身信息密度低。
    yield EvidenceItem(
      id: 'ev_cli_artifacts',
      kind: EvidenceKind.artifact,
      level: RedactionLevel.public,
      summary: '${entries.length} artifact entries',
      payload: {
        'count': entries.length,
        'complete': artifacts['entriesComplete'],
        'sample': [
          for (final entry in entries.take(10))
            if (entry is Map) entry['path'],
        ],
      },
    );
  }

  /// 运行一次研判并返回渲染好的文本。
  static Future<String> run(
    AnalysisOutcome outcome, {
    required AiProvider provider,
    String format = 'json',
    String language = 'zh-Hans',
  }) async {
    final json = outcome.json;
    final evidence = buildEvidence(json);
    final artifact = (json['inputArtifact'] as Map?)?.cast<String, dynamic>();
    final orchestrator = AiAnalysisOrchestrator(
      provider: provider,
      language: language,
    );
    final result = await orchestrator.analyze(
      package: evidence,
      engineVersion:
          (json['engineVersions'] as Map?)?['engine'] as String? ?? 'unknown',
      rulesVersion:
          (json['rulesVersions'] as Map?)?['security'] as String? ?? 'unknown',
    );
    // `packageId` 在报告里是包的稳定标识；CLI 侧与证据包保持一致。
    assert(result.metadata.packageId == evidence.artifactId);
    assert(artifact == null || artifact['fileName'] != null);
    return switch (format) {
      'markdown' => AiReportText.markdown(result, language: language),
      'html' => AiReportHtml.render(result, language: language),
      _ => AiReportText.json(result),
    };
  }

  /// 从命令行参数构造 Provider。
  ///
  /// Key 只接受参数或环境变量，不读配置文件：CLI 常被脚本调用，把凭据写进
  /// 仓库里的配置是更糟的默认值。
  static AiProvider? provider({
    required String providerId,
    required String baseUrl,
    required String model,
    String? apiKey,
  }) {
    final key = apiKey ?? Platform.environment['APPINFOTOOL_AI_KEY'];
    if (key == null || key.trim().isEmpty) return null;
    if (providerId == 'gemini') {
      return GeminiProvider(
        GeminiConfig(
          id: 'gemini',
          displayName: 'Gemini',
          baseUrl: baseUrl,
          model: model,
          apiKey: key,
        ),
        transport: IoHttpTransport(),
      );
    }
    return OpenAiCompatibleProvider(
      OpenAiCompatibleConfig(
        id: providerId,
        displayName: providerId,
        baseUrl: baseUrl,
        model: model,
        apiKey: key,
      ),
      transport: IoHttpTransport(),
    );
  }

  /// 把结果写入文件或标准输出；`--out` 为空时写 stdout。
  static Future<void> write(String text, {String? outPath}) async {
    if (outPath == null || outPath.isEmpty) {
      stdout.write(text);
      if (!text.endsWith('\n')) stdout.writeln();
      return;
    }
    final file = File(outPath);
    await file.parent.create(recursive: true);
    await file.writeAsString(text);
    stdout.writeln('AI report written to ${file.path}');
  }

  /// 供脚本读取的 JSON 摘要（不含正文），用于 `--ai-summary`。
  static Map<String, Object?> summaryOf(String renderedJson) {
    final decoded = jsonDecode(renderedJson);
    if (decoded is! Map) return const {};
    return {
      'status': (decoded['overall'] as Map?)?['status'],
      'families': [
        for (final family in (decoded['families'] as List? ?? const []))
          if (family is Map) family['id'],
      ],
      'refused': decoded['refusal'] != null,
    };
  }
}
