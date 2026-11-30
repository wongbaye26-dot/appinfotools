import 'dart:convert';

import 'models.dart';

/// 把一次 AI 研判渲染成可存档的文本。
///
/// 与界面渲染分开：界面按语言取文案，这里刻意只输出**稳定标识 + 原始文本**
/// （`severity`、`family`、证据 id、模型给的 rationale），因为它会进文件、
/// 进 diff、进别人机器上的复现。翻译会随语言版本变，存档不该跟着变。
class AiReportText {
  const AiReportText._();

  /// 完整结果（含执行信息）。契约之外的字段放在这里，不污染 `ai-report-1`。
  static const String schemaVersion = 'ai-report-1';

  static String json(AiAnalysisResult result) =>
      const JsonEncoder.withIndent('  ').convert(result.toJsonWithExecution());

  /// 便于人读的 Markdown。没有证据就写「未分析」，不写「无风险」。
  static String markdown(AiAnalysisResult result) {
    final out = StringBuffer()
      ..writeln('# AI security analysis')
      ..writeln();

    final overall = result.overall;
    out
      ..writeln('- Schema: `$schemaVersion`')
      ..writeln('- Status: **${overall.status}**')
      ..writeln('- Provider: `${result.metadata.provider}` / '
          '`${result.metadata.model}`')
      ..writeln('- Generated: ${result.metadata.generatedAt.toIso8601String()}')
      ..writeln('- Batches: ${result.batchesSucceeded} succeeded, '
          '${result.batchesFailed} failed');

    final refusal = result.refusal;
    if (refusal != null) {
      out
        ..writeln()
        ..writeln('## Refused')
        ..writeln()
        ..writeln('Code: `${refusal.code}`')
        ..writeln();
      for (final reason in refusal.reasons) {
        out.writeln('- $reason');
      }
    }

    if (overall.summary.trim().isNotEmpty) {
      out
        ..writeln()
        ..writeln('## Summary')
        ..writeln()
        ..writeln(overall.summary.trim());
    }

    if (result.families.isNotEmpty) {
      out
        ..writeln()
        ..writeln('## Families');
      for (final family in result.families) {
        out
          ..writeln()
          ..writeln('### ${family.id}')
          ..writeln()
          ..writeln('- Status: `${family.status}`')
          ..writeln('- Severity: `${family.severity}`')
          ..writeln('- Confidence: `${family.confidence}`');
        if (family.rationale.trim().isNotEmpty) {
          out
            ..writeln()
            ..writeln(family.rationale.trim());
        }
        if (family.evidenceIds.isNotEmpty) {
          out
            ..writeln()
            ..writeln('Evidence: ${family.evidenceIds.join(', ')}');
        }
        if (family.counterEvidence.trim().isNotEmpty) {
          out
            ..writeln()
            ..writeln('Counter-evidence: ${family.counterEvidence.trim()}');
        }
        if (family.gaps.isNotEmpty) {
          out
            ..writeln()
            ..writeln('Gaps:');
          for (final line in family.gaps) {
            out.writeln('- $line');
          }
        }
      }
    }

    final gaps = overall.limitations;
    if (gaps.isNotEmpty) {
      out
        ..writeln()
        ..writeln('## Limitations');
      for (final line in gaps) {
        out.writeln('- $line');
      }
    }

    out
      ..writeln()
      ..writeln('---')
      ..writeln(
        'Produced by AppInfoTool from static evidence. '
        'Absence of a finding is not proof of safety.',
      );
    return out.toString();
  }
}
