// AI 研判结果的自包含 HTML。
//
// 为什么要单独写一份：Markdown 适合终端与 diff，但给业务方看的时候，
// 一个能直接双击打开、不依赖外网的页面更实用。这里不复用 CLI 的
// ReportHtml —— 那份的报告结构完全不同（v16 报告 vs ai-report-1）。
//
// 三条约束与 CLI 报告保持一致：
// 1. 单文件、样式内联、无外链；
// 2. 所有文本（族名、rationale、证据摘要）都来自不可信输入，必须转义；
// 3. 只渲染模型已经给出、并通过校验器校验的结果，不在这里补结论。

import '../ai_analysis.dart';

abstract final class AiReportHtml {
  /// 渲染一份 AI 研判结果。
  ///
  /// [language] 只影响界面文案（标题、列名、枚举标签），不影响契约值：
  /// 族 id、证据 id、status/severity/confidence 原样输出，方便与其他工具对齐。
  static String render(AiAnalysisResult result, {String language = 'en'}) {
    final lang = languageFromCode(language);
    final labels = _Labels.of(lang);
    final metadata = result.metadata;

    final buffer = StringBuffer()
      ..writeln('<!doctype html>')
      ..writeln('<html lang="${lang == AiReportLanguage.zh ? 'zh' : 'en'}">')
      ..writeln('<head><meta charset="utf-8">')
      ..writeln(
        '<meta name="viewport" content="width=device-width, initial-scale=1">',
      )
      ..writeln(
        '<title>${_escape(labels.title)} — ${_escape(metadata.provider)}</title>',
      )
      ..writeln('<style>$_css</style></head><body>');

    buffer
      ..writeln('<header><div class="kicker">AppInfoTool · AI security</div>')
      ..writeln('<h1>${_escape(labels.title)}</h1>')
      ..writeln('<p class="meta">${_escape([
        '${metadata.provider} / ${metadata.model}',
        '${labels.generatedAt} ${metadata.generatedAt.toIso8601String()}',
        '${labels.batches} ${result.batchesSucceeded}+${result.batchesFailed}',
      ].join(' · '))}</p>')
      ..writeln('</header><main>');

    if (result.refused) {
      final refusal = result.refusal!;
      buffer
        ..writeln('<section class="card refused">')
        ..writeln('<h2>${_escape(labels.refused)}</h2>')
        ..writeln('<p class="code">${_escape(refusal.code)}</p>');
      for (final reason in refusal.reasons) {
        buffer.writeln('<p class="mono">${_escape(reason)}</p>');
      }
      buffer.writeln('</section>');
    }

    // 总体结论
    final overall = result.overall;
    buffer
      ..writeln('<section class="card">')
      ..writeln('<h2>${_escape(labels.overall)}</h2>')
      ..writeln(
        '<p><span class="chip ${_statusClass(overall.status)}">'
        '${_escape(_statusLabel(overall.status, labels))}</span></p>',
      );
    if (overall.summary.isNotEmpty) {
      buffer.writeln('<p>${_escape(overall.summary)}</p>');
    }
    if (result.comparison != null) {
      buffer.writeln(
        '<p class="mono">${_escape(result.comparison!.baseLabel ?? '')} → '
        '${_escape(result.comparison!.targetLabel ?? '')}</p>',
      );
    }
    buffer.writeln('</section>');

    // 每个风险族一张卡
    for (final family in result.families) {
      final severity = _severityOf(family);
      buffer
        ..writeln('<section class="card family">')
        ..writeln(
          '<h2>${_escape(family.id)}'
          '<span class="sev ${_severityClass(severity)}">'
          '${_escape(_severityText(severity, labels))}</span></h2>',
        )
        ..writeln(
          '<p class="meta">${_escape(labels.status)}: '
          '${_escape(_statusLabel(family.status, labels))} · '
          '${_escape(labels.confidence)}: '
          '${_escape(_confidenceLabel(family.confidence, labels))}</p>',
        );
      if (family.rationale.isNotEmpty) {
        buffer.writeln('<p>${_escape(family.rationale)}</p>');
      }
      if (family.evidenceIds.isNotEmpty) {
        buffer
          ..writeln('<h3>${_escape(labels.evidence)}</h3>')
          ..writeln('<ul>');
        for (final id in family.evidenceIds) {
          final ref = _evidenceById(result, id);
          final suffix = ref == null || ref.summary.isEmpty
              ? ''
              : ' · ${_escape(ref.summary)}';
          buffer.writeln(
            '<li><code>${_escape(id)}</code>$suffix</li>',
          );
        }
        buffer.writeln('</ul>');
      }
      if (family.counterEvidence.isNotEmpty) {
        buffer
          ..writeln('<h3>${_escape(labels.counterEvidence)}</h3>')
          ..writeln('<p>${_escape(family.counterEvidence)}</p>');
      }
      if (family.gaps.isNotEmpty) {
        buffer
          ..writeln('<h3>${_escape(labels.gaps)}</h3>')
          ..writeln('<ul>');
        for (final item in family.gaps) {
          buffer.writeln('<li>${_escape(item)}</li>');
        }
        buffer.writeln('</ul>');
      }
      buffer.writeln('</section>');
    }

    // 覆盖缺口：只列不完整的维度，完整的不铺开
    final gaps = result.coverage
        .where((dimension) => dimension.status != 'covered')
        .toList(growable: false);
    if (gaps.isNotEmpty) {
      buffer
        ..writeln('<section class="card">')
        ..writeln('<h2>${_escape(labels.coverage)}</h2>')
        ..writeln('<table><thead><tr>')
        ..writeln(
          '<th>${_escape(labels.dimension)}</th>'
          '<th>${_escape(labels.status)}</th></tr></thead><tbody>',
        );
      for (final dimension in gaps) {
        buffer.writeln(
          '<tr><td class="mono">${_escape(dimension.id)}</td>'
          '<td>${_escape(_statusLabel(dimension.status, labels))}</td>'
          '</tr>',
        );
      }
      buffer.writeln('</tbody></table></section>');
    }

    buffer
      ..writeln(
        '<footer>${_escape(labels.footer)} · schema '
        '${_escape(AiReportText.schemaVersion)}</footer>',
      )
      ..writeln('</main></body></html>');
    return buffer.toString();
  }

  static String _statusKey(String status) => status.toLowerCase();
  static String _severityKey(String severity) => severity.toLowerCase();

  /// 主报告附录用的片段：不带 `<html>`、不带 `<style>`，样式全部内联，
  /// 避免与主报告的 CSS 互相覆盖。
  static String section(AiAnalysisResult result, {String language = 'en'}) {
    final lang = languageFromCode(language);
    final labels = _Labels.of(lang);
    final out = StringBuffer()
      ..writeln('<section style="margin-top:28px;padding:18px 20px;'
          'background:#fbfbfd;border:1px solid #e5e5ea;border-radius:12px">')
      ..writeln('<h2 style="font-size:16px;margin:0 0 6px">'
          '${_escape(labels.title)}</h2>')
      ..writeln('<p style="color:#6e6e73;font-size:12px;margin:0 0 12px">'
          'schema ${_escape(AiReportText.schemaVersion)} · '
          '${_escape(result.metadata.provider)}/${_escape(result.metadata.model)} · '
          '${_escape(labels.generatedAt)} '
          '${_escape(result.metadata.generatedAt.toIso8601String())}</p>');
    if (result.refused) {
      out.writeln('<p style="color:#b3261e"><strong>${_escape(labels.refused)}'
          '</strong></p>');
    }
    out.writeln('<table style="width:100%;border-collapse:collapse">'
        '<thead><tr>'
        '<th style="text-align:left;padding:4px 6px;font-size:12px;color:#6e6e73">'
        '${_escape(labels.dimension)}</th>'
        '<th style="text-align:left;padding:4px 6px;font-size:12px;color:#6e6e73">'
        '${_escape(labels.status)}</th>'
        '<th style="text-align:left;padding:4px 6px;font-size:12px;color:#6e6e73">'
        '${_escape(labels.severity)}</th>'
        '</tr></thead><tbody>');
    for (final family in result.families) {
      out.writeln('<tr>'
          '<td style="padding:4px 6px;font-family:ui-monospace,monospace;'
          'font-size:12px">${_escape(family.id)}</td>'
          '<td style="padding:4px 6px;font-size:12px">'
          '${_escape(_statusLabel(family.status, labels))}</td>'
          '<td style="padding:4px 6px;font-size:12px">'
          '${_escape(_severityText(family.severity, labels))}</td>'
          '</tr>');
    }
    out.writeln('</tbody></table>');
    if (result.overall.summary.isNotEmpty) {
      out.writeln('<p style="margin:10px 0 0">'
          '${_escape(result.overall.summary)}</p>');
    }
    out.writeln('</section>');
    return out.toString();
  }

  static AiEvidenceRef? _evidenceById(AiAnalysisResult result, String id) {
    for (final ref in result.evidence) {
      if (ref.id == id) return ref;
    }
    return null;
  }

  static String _severityOf(AiFamilyAssessment family) {
    // 模型给出的 family 级 severity 是核心判定；没有就按 status 推最低档，
    // 但不抬升：unknown 就是 unknown。
    return family.severity;
  }

  static String _statusLabel(String status, _Labels labels) =>
      switch (_statusKey(status)) {
        'confirmed' => labels.confirmed,
        'suspected' => labels.suspected,
        'capability_only' => labels.capabilityOnly,
        'insufficient_evidence' => labels.insufficient,
        'not_applicable' => labels.notApplicable,
        _ => status,
      };

  static String _severityLabel(String severity, _Labels labels) =>
      switch (_severityKey(severity)) {
        'critical' => labels.critical,
        'high' => labels.high,
        'medium' => labels.medium,
        'low' => labels.low,
        'info' => labels.info,
        _ => labels.unknown,
      };

  /// 严重度既给本地化标签，也保留契约值，避免中文页面无法与 JSON 对照。
  static String _severityText(String severity, _Labels labels) {
    final label = _severityLabel(severity, labels);
    final code = severity.toUpperCase();
    return label.toUpperCase() == code ? code : '$label（$code）';
  }

  static String _confidenceLabel(String confidence, _Labels labels) =>
      switch (_statusKey(confidence)) {
        'high' => labels.high,
        'medium' => labels.medium,
        'low' => labels.low,
        _ => labels.insufficient,
      };

  static String _statusClass(String status) => switch (_statusKey(status)) {
        'confirmed' => 'bad',
        'suspected' => 'warn',
        'capability_only' => 'info',
        _ => 'mute',
      };

  static String _severityClass(String severity) =>
      switch (_severityKey(severity)) {
        'critical' => 'bad',
        'high' => 'bad',
        'medium' => 'warn',
        'low' => 'info',
        _ => 'mute',
      };

  static String _escape(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&#39;');

  static const String _css = '''
:root { color-scheme: light; }
* { box-sizing: border-box; }
body { margin: 0; padding: 32px; background: #f7f7f9; color: #1c1c1e;
  font: 14px/1.65 -apple-system, "PingFang SC", "Noto Sans CJK SC", sans-serif; }
main { max-width: 900px; margin: 0 auto; }
header { max-width: 900px; margin: 0 auto 24px; }
.kicker { font: 600 11px/1 ui-monospace, monospace; letter-spacing: .12em;
  text-transform: uppercase; color: #6e6e73; }
h1 { font-size: 26px; margin: 8px 0; }
h2 { font-size: 16px; margin: 0 0 8px; display: flex; gap: 8px;
  align-items: center; }
h3 { font-size: 12px; margin: 14px 0 4px; color: #6e6e73;
  text-transform: uppercase; letter-spacing: .08em; }
.meta { color: #6e6e73; font-size: 12px; margin: 4px 0; }
.card { background: #fff; border: 1px solid #e5e5ea; border-radius: 12px;
  padding: 18px 20px; margin-bottom: 14px; }
.card.refused { border-color: #ffb4a8; background: #fff6f4; }
.chip, .sev { display: inline-block; padding: 2px 8px; border-radius: 999px;
  font-size: 11px; font-weight: 600; }
.chip.bad, .sev.bad { background: #ffe5e1; color: #b3261e; }
.chip.warn, .sev.warn { background: #fff1d6; color: #8a5300; }
.chip.info, .sev.info { background: #e3f0ff; color: #08427b; }
.chip.mute, .sev.mute { background: #eee; color: #555; }
ul { margin: 4px 0 0; padding-left: 22px; }
li { margin: 3px 0; }
code, .mono { font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
  font-size: 12px; }
code { background: #f0f0f4; padding: 1px 5px; border-radius: 4px; }
table { width: 100%; border-collapse: collapse; }
th, td { text-align: left; padding: 6px 8px; border-bottom: 1px solid #eee;
  font-size: 13px; }
th { color: #6e6e73; font-weight: 600; }
footer { max-width: 900px; margin: 24px auto 0; color: #6e6e73; font-size: 12px; }
''';
}

/// 与 `report_text.dart` 保持同一套语言枚举，避免两份中文文案漂移。
class _Labels {
  const _Labels({
    required this.title,
    required this.overall,
    required this.refused,
    required this.status,
    required this.confidence,
    required this.severity,
    required this.evidence,
    required this.gaps,
    required this.counterEvidence,
    required this.coverage,
    required this.dimension,
    required this.covered,
    required this.generatedAt,
    required this.batches,
    required this.footer,
    required this.confirmed,
    required this.suspected,
    required this.capabilityOnly,
    required this.insufficient,
    required this.notApplicable,
    required this.critical,
    required this.high,
    required this.medium,
    required this.low,
    required this.info,
    required this.unknown,
  });

  final String title, overall, refused, status, confidence, severity;
  final String evidence, gaps, counterEvidence, coverage, dimension, covered;
  final String generatedAt, batches, footer;
  final String confirmed, suspected, capabilityOnly, insufficient;
  final String notApplicable, critical, high, medium, low, info, unknown;

  static _Labels of(AiReportLanguage language) =>
      language == AiReportLanguage.zh ? _zh : _en;

  static const _en = _Labels(
    title: 'AI security analysis',
    overall: 'Overall',
    refused: 'Refused: insufficient evidence',
    status: 'Status',
    confidence: 'Confidence',
    severity: 'Severity',
    evidence: 'Evidence',
    gaps: 'Evidence gaps',
    counterEvidence: 'Counter-evidence',
    coverage: 'Coverage gaps',
    dimension: 'Dimension',
    covered: 'Covered',
    generatedAt: 'Generated',
    batches: 'Batches',
    footer: 'Capability evidence is not proof of data theft',
    confirmed: 'confirmed',
    suspected: 'suspected',
    capabilityOnly: 'capability only',
    insufficient: 'insufficient evidence',
    notApplicable: 'not applicable',
    critical: 'critical',
    high: 'high',
    medium: 'medium',
    low: 'low',
    info: 'info',
    unknown: 'unknown',
  );

  static const _zh = _Labels(
    title: 'AI 安全分析报告',
    overall: '总体结论',
    refused: '拒绝分析：证据不足',
    status: '判定',
    confidence: '置信度',
    severity: '严重度',
    evidence: '证据',
    gaps: '证据缺口',
    counterEvidence: '反向证据',
    coverage: '覆盖缺口',
    dimension: '维度',
    covered: '已覆盖',
    generatedAt: '生成时间',
    batches: '证据批次',
    footer: '能力证据不等于数据窃取事实',
    confirmed: '确认',
    suspected: '疑似',
    capabilityOnly: '仅能力',
    insufficient: '证据不足',
    notApplicable: '不适用',
    critical: '严重',
    high: '高',
    medium: '中',
    low: '低',
    info: '信息',
    unknown: '未知',
  );
}
