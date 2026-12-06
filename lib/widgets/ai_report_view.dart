import 'package:ai_analysis/ai_analysis.dart';
import 'package:material_ui/material_ui.dart';

import '../gen/strings.g.dart';

/// AI 研判结果的只读视图。
///
/// 刻意不提供「重新问一次」之外的交互：结果里每一句都必须能回到证据 id，
/// 让它像结论一样可编辑会很危险 —— 用户改了措辞，报告就不再是模型说过的话。
class AiReportView extends StatelessWidget {
  const AiReportView({super.key, required this.result, this.compact = false});

  final AiAnalysisResult result;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final refusal = result.refusal;
    if (refusal != null) {
      return _RefusalCard(refusal: refusal);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _OverallCard(result: result),
        const SizedBox(height: 10),
        for (final family in result.families) ...[
          _FamilyCard(family: family),
          const SizedBox(height: 8),
        ],
        if (result.coverage.isNotEmpty)
          _CoverageCard(dimensions: result.coverage),
        if (!compact) ...[
          const SizedBox(height: 8),
          Text(
            t.ai.result_footer(
              provider: result.metadata.provider,
              model: result.metadata.model,
              batches: result.batchesSucceeded,
            ),
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 10.5,
              color: theme.hintColor,
            ),
          ),
        ],
      ],
    );
  }
}

class _RefusalCard extends StatelessWidget {
  const _RefusalCard({required this.refusal});

  final AiAnalysisRefusal refusal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: theme.colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.block_outlined, size: 16, color: theme.hintColor),
                const SizedBox(width: 6),
                Text(
                  t.ai.refused,
                  style: theme.textTheme.labelLarge
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              t.ai.refused_hint,
              style: theme.textTheme.bodySmall
                  ?.copyWith(fontSize: 11, height: 1.5),
            ),
            if (refusal.reasons.isNotEmpty) ...[
              const SizedBox(height: 6),
              for (final reason in refusal.reasons)
                Text(
                  '· $reason',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: 'monospace',
                    fontFamilyFallback: const ['Menlo', 'Courier'],
                    fontSize: 10.5,
                    color: theme.hintColor,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _OverallCard extends StatelessWidget {
  const _OverallCard({required this.result});

  final AiAnalysisResult result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome_outlined,
                    size: 16, color: theme.colorScheme.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    t.ai.overall,
                    style: theme.textTheme.labelLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                _StatusChip(status: result.overall.status),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              result.overall.summary,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(fontSize: 12, height: 1.55),
            ),
            if (result.overall.limitations.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final item in result.overall.limitations)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    '· $item',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 10.5,
                      color: theme.hintColor,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FamilyCard extends StatelessWidget {
  const _FamilyCard({required this.family});

  final AiFamilyAssessment family;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    aiFamilyLabel(family.id),
                    style: theme.textTheme.labelLarge
                        ?.copyWith(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
                _MiniChip(
                  text: '${_severityLabel(family.severity)} · '
                      '${_confidenceLabel(family.confidence)}',
                  tone: _severityTone(family.severity, theme),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              family.rationale,
              style: theme.textTheme.bodySmall
                  ?.copyWith(fontSize: 11.5, height: 1.55),
            ),
            if (family.evidenceIds.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final id in family.evidenceIds) _EvidenceRef(id: id),
                ],
              ),
            ],
            if (family.counterEvidence.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                t.ai.counter_evidence(text: family.counterEvidence),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 10.5,
                  color: theme.hintColor,
                ),
              ),
            ],
            if (family.gaps.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                t.ai.gaps(text: family.gaps.join('；')),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 10.5,
                  color: theme.hintColor,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CoverageCard extends StatelessWidget {
  const _CoverageCard({required this.dimensions});

  final List<AiCoverageDimension> dimensions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final partial = dimensions
        .where((d) =>
            d.status == 'partial' ||
            d.status == 'missing' ||
            d.status == 'notScanned' ||
            d.status == 'failed')
        .toList();
    if (partial.isEmpty) return const SizedBox.shrink();
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              t.ai.coverage_title,
              style: theme.textTheme.labelMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            for (final d in partial)
              Text(
                '· ${d.id} — ${d.status}',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                  fontFamilyFallback: const ['Menlo', 'Courier'],
                  fontSize: 10.5,
                  color: theme.hintColor,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EvidenceRef extends StatelessWidget {
  const _EvidenceRef({required this.id});

  final String id;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Text(
        id,
        style: TextStyle(
          fontFamily: 'monospace',
          fontFamilyFallback: const ['Menlo', 'Courier'],
          fontSize: 9.5,
          color: theme.hintColor,
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _MiniChip(
      text: switch (status) {
        'confirmed' => t.ai.status_confirmed,
        'suspected' => t.ai.status_suspected,
        'capability_only' => t.ai.status_capability,
        'not_applicable' => t.ai.status_not_applicable,
        _ => t.ai.status_unknown,
      },
      tone: switch (status) {
        'confirmed' => theme.colorScheme.errorContainer,
        'suspected' => theme.colorScheme.tertiaryContainer,
        _ => theme.colorScheme.surfaceContainerHighest,
      },
    );
  }
}

class _MiniChip extends StatelessWidget {
  const _MiniChip({required this.text, required this.tone});

  final String text;
  final Color tone;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: tone,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600),
      ),
    );
  }
}

Color _severityTone(String severity, ThemeData theme) => switch (severity) {
      'CRITICAL' || 'HIGH' => theme.colorScheme.errorContainer,
      'MEDIUM' => theme.colorScheme.tertiaryContainer,
      _ => theme.colorScheme.surfaceContainerHighest,
    };

String _severityLabel(String severity) => switch (severity) {
      'CRITICAL' => t.ai.sev_critical,
      'HIGH' => t.ai.sev_high,
      'MEDIUM' => t.ai.sev_medium,
      'LOW' => t.ai.sev_low,
      'INFO' => t.ai.sev_info,
      _ => t.ai.sev_unknown,
    };

String _confidenceLabel(String confidence) => switch (confidence) {
      'HIGH' => t.ai.conf_high,
      'MEDIUM' => t.ai.conf_medium,
      'LOW' => t.ai.conf_low,
      _ => t.ai.conf_insufficient,
    };

/// 六个风险族的本地化名称。
String aiFamilyLabel(String id) => switch (id) {
      'permission_exposure' => t.ai.family_permission,
      'sdk_privacy' => t.ai.family_sdk,
      'secrets_exposure' => t.ai.family_secrets,
      'data_exfiltration' => t.ai.family_dataflow,
      'crypto_theft' => t.ai.family_crypto,
      'integrity_tampering' => t.ai.family_integrity,
      _ => id,
    };
