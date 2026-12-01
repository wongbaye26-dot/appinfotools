import 'dart:convert';

import 'models.dart';

/// 报告文本的界面语言。只影响**标题与枚举的展示名**，不影响 id、
/// 原始 rationale 与 JSON 键 —— 那些是契约，翻译会让存档与校验失真。
enum AiReportLanguage { en, zh }

AiReportLanguage languageFromCode(String code) =>
    code.toLowerCase().startsWith('zh')
        ? AiReportLanguage.zh
        : AiReportLanguage.en;

/// 把一次 AI 研判渲染成可存档的文本。
///
/// 与界面渲染分开：这里输出**稳定标识 + 原始文本**（`severity`、`family`、
/// 证据 id、模型给的 rationale），因为它会进文件、进 diff、进别人机器上的
/// 复现。语言只切换标题与英文枚举的中文旁注，不翻译模型原文。
class AiReportText {
  const AiReportText._();

  /// 完整结果（含执行信息）。契约之外的字段放在这里，不污染 `ai-report-1`。
  static const String schemaVersion = 'ai-report-1';

  static String json(AiAnalysisResult result) =>
      const JsonEncoder.withIndent('  ').convert(result.toJsonWithExecution());

  /// 便于人读的 Markdown。没有证据就写「未分析」，不写「无风险」。
  static String markdown(
    AiAnalysisResult result, {
    String language = 'en',
  }) {
    final lang = languageFromCode(language);
    final t = _Labels.of(lang);
    final out = StringBuffer()
      ..writeln(t.title)
      ..writeln();

    final overall = result.overall;
    out
      ..writeln('- ${t.schema}: `$schemaVersion`')
      ..writeln('- ${t.status}: **${_status(overall.status, lang)}**')
      ..writeln('- ${t.provider}: `${result.metadata.provider}` / '
          '`${result.metadata.model}`')
      ..writeln('- ${t.generated}: '
          '${result.metadata.generatedAt.toIso8601String()}')
      ..writeln('- ${t.batches}: ${result.batchesSucceeded} '
          '${t.succeeded}, ${result.batchesFailed} ${t.failed}');

    final refusal = result.refusal;
    if (refusal != null) {
      out
        ..writeln()
        ..writeln('## ${t.refused}')
        ..writeln()
        ..writeln('${t.code}: `${refusal.code}`')
        ..writeln();
      for (final reason in refusal.reasons) {
        out.writeln('- ${_reason(reason, lang)}');
      }
    }

    final summary = _summary(result, lang);
    if (summary.isNotEmpty) {
      out
        ..writeln()
        ..writeln('## ${t.summary}')
        ..writeln()
        ..writeln(summary);
    }

    final evidenceById = {
      for (final e in result.evidence) e.id: e,
    };

    if (result.families.isNotEmpty) {
      out
        ..writeln()
        ..writeln('## ${t.families}');
      for (final family in result.families) {
        out
          ..writeln()
          ..writeln('### ${family.id}${t.familySuffix(family.id)}')
          ..writeln()
          ..writeln('- ${t.statusLabel}: ${_status(family.status, lang)}')
          ..writeln('- ${t.severityLabel}: '
              '${_severity(family.severity, lang)}')
          ..writeln('- ${t.confidenceLabel}: '
              '${_confidence(family.confidence, lang)}');
        if (family.rationale.trim().isNotEmpty) {
          out
            ..writeln()
            ..writeln(family.rationale.trim());
        }
        if (family.evidenceIds.isNotEmpty) {
          out
            ..writeln()
            ..writeln('**${t.evidence}（${family.evidenceIds.length}）**')
            ..writeln();
          for (final id in family.evidenceIds) {
            final ref = evidenceById[id];
            out.writeln('- `$id`'
                '${ref == null ? '' : ' · ${_ellipsis(ref.summary, 80)}'}');
          }
        }
        if (family.counterEvidence.trim().isNotEmpty) {
          out
            ..writeln()
            ..writeln('**${t.counterEvidence}'
                '${lang == AiReportLanguage.zh ? '：' : ':'}** '
                '${family.counterEvidence.trim()}');
        }
        if (family.gaps.isNotEmpty) {
          out
            ..writeln()
            ..writeln(
                '**${t.gaps}${lang == AiReportLanguage.zh ? '：' : ':'}**');
          for (final line in family.gaps) {
            out.writeln('- $line');
          }
        }
      }
    }

    if (result.evidence.isNotEmpty) {
      out
        ..writeln()
        ..writeln('## ${t.evidenceIndex}')
        ..writeln()
        ..writeln('| ${t.evidenceId} | ${t.kind} | ${t.summary} |')
        ..writeln('| --- | --- | --- |');
      for (final e in result.evidence) {
        out.writeln('| `${e.id}` | ${e.kind} | '
            '${_cell(_ellipsis(e.summary, 120))} |');
      }
    }

    final gaps = overall.limitations;
    if (gaps.isNotEmpty) {
      out
        ..writeln()
        ..writeln('## ${t.limitations}');
      for (final line in gaps) {
        out.writeln('- ${_reason(line, lang)}');
      }
    }

    out
      ..writeln()
      ..writeln('---')
      ..writeln(t.footer);
    return out.toString();
  }

  /// 报告顶部的「总结」。
  ///
  /// 引擎生成的 `overall.summary` 是固定英文模板；中文报告直接用它会出现
  /// 「中文标题 + 英文摘要」。这里按结构化数据**重新组织句子**：族数量、
  /// 最高严重度、批次成败，并逐族列出判定，读者不必翻到下一节才知道结论。
  static String _summary(AiAnalysisResult result, AiReportLanguage lang) {
    if (result.families.isEmpty) return '';
    final highest = result.families.map((f) => f.severity).fold<String>(
          'UNKNOWN',
          (a, b) => _severityRank(b) > _severityRank(a) ? b : a,
        );
    if (lang == AiReportLanguage.en) {
      final lines = <String>[
        '$result.families.length families assessed; highest severity '
            '$highest. Static evidence only.',
      ];
      for (final f in result.families) {
        lines.add('- ${f.id}: ${f.status} / ${f.severity} / ${f.confidence}');
      }
      if (result.batchesFailed > 0) {
        lines.add('- ${result.batchesFailed} evidence batch(es) failed; '
            'the conclusions below do not cover them.');
      }
      return lines.join('\n');
    }
    final lines = <String>[
      '共 ${result.families.length} 个风险族；最高严重度：'
          '${_severity(highest, lang)}。本报告仅基于静态证据，'
          '「存在某项能力」不等于「已经发生该行为」。',
    ];
    for (final f in result.families) {
      lines.add('- ${_familyName(f.id)}：${_status(f.status, lang)}，'
          '严重度 ${_severity(f.severity, lang)}，'
          '置信度 ${_confidence(f.confidence, lang)}');
    }
    if (result.batchesFailed > 0) {
      lines.add('- 有 ${result.batchesFailed} 个证据批次失败，'
          '下列结论未覆盖这些批次。');
    }
    return lines.join('\n');
  }

  static int _severityRank(String value) => switch (value) {
        'CRITICAL' => 5,
        'HIGH' => 4,
        'MEDIUM' => 3,
        'LOW' => 2,
        'INFO' => 1,
        _ => 0,
      };

  static String _status(String value, AiReportLanguage lang) {
    if (lang == AiReportLanguage.en) return value;
    final zh = switch (value) {
      'confirmed' => '已确认',
      'suspected' => '疑似',
      'capability_only' => '仅有能力',
      'unknown' => '未知',
      'not_applicable' => '不适用',
      _ => value,
    };
    return '$zh（$value）';
  }

  static String _severity(String value, AiReportLanguage lang) {
    if (lang == AiReportLanguage.en) return '`$value`';
    final zh = switch (value) {
      'CRITICAL' => '严重',
      'HIGH' => '高',
      'MEDIUM' => '中',
      'LOW' => '低',
      'INFO' => '提示',
      'UNKNOWN' => '未知',
      _ => value,
    };
    return '$zh（`$value`）';
  }

  static String _confidence(String value, AiReportLanguage lang) {
    if (lang == AiReportLanguage.en) return value;
    final zh = switch (value) {
      'HIGH' => '高',
      'MEDIUM' => '中',
      'LOW' => '低',
      'INSUFFICIENT' => '不足',
      _ => value,
    };
    return '$zh（$value）';
  }

  static String _familyName(String id) => switch (id) {
        'permission_exposure' => '权限与组件暴露',
        'sdk_privacy' => '第三方 SDK 与隐私',
        'secrets_exposure' => '密钥与凭据暴露',
        'data_exfiltration' => '数据外传',
        'crypto_theft' => '数字资产窃取（相册/OCR）',
        'integrity_tampering' => '完整性与重打包',
        _ => id,
      };

  /// 引擎写进 limitations 的是稳定 code（`batch_failed:2`、
  /// `coverage_partial` 等），中文报告给一句人话旁注，但保留原 code。
  static String _reason(String raw, AiReportLanguage lang) {
    if (lang == AiReportLanguage.en) return raw;
    final code = raw.split(':').first;
    final zh = switch (code) {
      'no_evidence' => '没有可发送的证据',
      'evidence_truncated' => '证据超出预算被截断',
      'coverage_partial' => '部分维度未完整覆盖',
      'coverage_failed' => '部分维度扫描失败',
      'coverage_not_scanned' => '部分维度未扫描',
      'sample_hardened' => '样本疑似加固，静态证据有限',
      'sample_encrypted' => '样本被加密，静态证据有限',
      'budget_too_small' => '预算过小，无法装下证据',
      'bash_failed' => '批次失败',
      _ => null,
    };
    if (raw.startsWith('batch_failed')) {
      return '批次失败：${raw.split(':').last}';
    }
    if (raw.startsWith('batches_truncated')) {
      return '批次被截断：${raw.split(':').last}';
    }
    return zh == null ? raw : '$zh（$raw）';
  }

  static String _ellipsis(String text, int max) {
    final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (flat.length <= max) return flat;
    return '${flat.substring(0, max)}…';
  }

  static String _cell(String text) => text.replaceAll('|', r'\|');
}

class _Labels {
  const _Labels({
    required this.title,
    required this.schema,
    required this.status,
    required this.provider,
    required this.generated,
    required this.batches,
    required this.succeeded,
    required this.failed,
    required this.refused,
    required this.code,
    required this.summary,
    required this.families,
    required this.statusLabel,
    required this.severityLabel,
    required this.confidenceLabel,
    required this.evidence,
    required this.counterEvidence,
    required this.gaps,
    required this.evidenceIndex,
    required this.evidenceId,
    required this.kind,
    required this.limitations,
    required this.footer,
  });

  final String title;
  final String schema;
  final String status;
  final String provider;
  final String generated;
  final String batches;
  final String succeeded;
  final String failed;
  final String refused;
  final String code;
  final String summary;
  final String families;
  final String statusLabel;
  final String severityLabel;
  final String confidenceLabel;
  final String evidence;
  final String counterEvidence;
  final String gaps;
  final String evidenceIndex;
  final String evidenceId;
  final String kind;
  final String limitations;
  final String footer;

  String familySuffix(String id) => this == en ? '' : '（${_familyName(id)}）';

  static String _familyName(String id) => switch (id) {
        'permission_exposure' => '权限与组件暴露',
        'sdk_privacy' => '第三方 SDK 与隐私',
        'secrets_exposure' => '密钥与凭据暴露',
        'data_exfiltration' => '数据外传',
        'crypto_theft' => '数字资产窃取（相册/OCR）',
        'integrity_tampering' => '完整性与重打包',
        _ => id,
      };

  static const en = _Labels(
    title: '# AI security analysis',
    schema: 'Schema',
    status: 'Status',
    provider: 'Provider',
    generated: 'Generated',
    batches: 'Batches',
    succeeded: 'succeeded',
    failed: 'failed',
    refused: 'Refused',
    code: 'Code',
    summary: 'Summary',
    families: 'Families',
    statusLabel: 'Status',
    severityLabel: 'Severity',
    confidenceLabel: 'Confidence',
    evidence: 'Evidence',
    counterEvidence: 'Counter-evidence',
    gaps: 'Gaps',
    evidenceIndex: 'Evidence index',
    evidenceId: 'Evidence',
    kind: 'Kind',
    limitations: 'Limitations',
    footer: 'Produced by AppInfoTool from static evidence. '
        'Absence of a finding is not proof of safety.',
  );

  static const zh = _Labels(
    title: '# AI 安全分析报告',
    schema: '报告 schema',
    status: '结论状态',
    provider: '模型服务',
    generated: '生成时间',
    batches: '证据批次',
    succeeded: '成功',
    failed: '失败',
    refused: '拒绝分析',
    code: '原因代码',
    summary: '总结',
    families: '风险族',
    statusLabel: '判定',
    severityLabel: '严重度',
    confidenceLabel: '置信度',
    evidence: '证据',
    counterEvidence: '反向证据',
    gaps: '证据缺口',
    evidenceIndex: '证据索引',
    evidenceId: '证据 ID',
    kind: '类型',
    limitations: '局限',
    footer: '由 AppInfoTool 基于静态证据生成。'
        '没有发现某项问题，不等于样本安全。',
  );

  static _Labels of(AiReportLanguage lang) =>
      lang == AiReportLanguage.zh ? zh : en;
}
