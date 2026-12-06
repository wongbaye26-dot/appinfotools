import 'package:analysis_model/analysis_model.dart';
import 'package:material_ui/material_ui.dart';

import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/widgets/security_finding_card.dart';

/// 安全发现列表：按严重程度分组，可筛选。
///
/// 早先是「一条发现一张卡」平铺，几十条时读者要靠滚动去数 P0 有几种。
/// 这里把严重度做成可点的筛选 chip，并按档位分段，段头带计数；卡片本身
/// 仍复用 [SecurityFindingCard]，处置、证据展开等行为不变。
class SecurityFindingsPanel extends StatefulWidget {
  const SecurityFindingsPanel({super.key, required this.findings});

  final List<SecurityFinding> findings;

  @override
  State<SecurityFindingsPanel> createState() => _SecurityFindingsPanelState();
}

class _SecurityFindingsPanelState extends State<SecurityFindingsPanel> {
  SecuritySeverity? _filter;

  @override
  Widget build(BuildContext context) {
    final t = TranslationProvider.of(context).translations;
    final theme = Theme.of(context);

    final counts = <SecuritySeverity, int>{};
    for (final finding in widget.findings) {
      counts[finding.severity] = (counts[finding.severity] ?? 0) + 1;
    }

    final shown = _filter == null
        ? widget.findings
        : widget.findings
            .where((f) => f.severity == _filter)
            .toList(growable: false);

    final grouped = <SecuritySeverity, List<SecurityFinding>>{};
    for (final finding in shown) {
      grouped.putIfAbsent(finding.severity, () => []).add(finding);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _SeverityChip(
                label:
                    t.security.findings_all(count: '${widget.findings.length}'),
                selected: _filter == null,
                tone: theme.colorScheme.primary,
                onTap: () => setState(() => _filter = null),
              ),
              for (final severity in SecuritySeverity.values)
                if ((counts[severity] ?? 0) > 0)
                  _SeverityChip(
                    label: '${_severityLabel(severity)} ${counts[severity]}',
                    selected: _filter == severity,
                    tone: _severityColor(theme, severity),
                    onTap: () => setState(
                        () => _filter = _filter == severity ? null : severity),
                  ),
            ],
          ),
        ),
        for (final severity in SecuritySeverity.values)
          if (grouped[severity] != null) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
              child: Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: _severityColor(theme, severity),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _severityLabel(severity),
                    style: theme.textTheme.labelSmall?.copyWith(
                      letterSpacing: 0.8,
                      fontWeight: FontWeight.w700,
                      color: _severityColor(theme, severity),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${grouped[severity]!.length}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            for (final finding in grouped[severity]!)
              SecurityFindingCard(finding: finding),
          ],
        if (shown.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text(t.security.findings_no_match,
                  style: theme.textTheme.bodySmall),
            ),
          ),
      ],
    );
  }
}

class _SeverityChip extends StatelessWidget {
  const _SeverityChip({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.tone,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color tone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 面板可能被放进没有 Material 祖先的容器（它在测试里就是这样渲染的，
    // 真实页面靠外层 Card；一旦换布局就又可能丢）。用透明 Material 兜住，
    // 保证 InkWell 在任何上下文都合法。
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: selected ? tone.withValues(alpha: 0.14) : null,
            border: Border.all(
              color:
                  selected ? tone.withValues(alpha: 0.5) : theme.dividerColor,
            ),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              fontSize: 11,
              color: selected ? tone : theme.colorScheme.onSurfaceVariant,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }
}

/// 与 finding 卡片保持同一套档位标识（P0…INFO），不另造译名。
String _severityLabel(SecuritySeverity severity) => switch (severity) {
      SecuritySeverity.p0 => 'P0',
      SecuritySeverity.p1 => 'P1',
      SecuritySeverity.p2 => 'P2',
      SecuritySeverity.p3 => 'P3',
      SecuritySeverity.info => 'INFO',
      SecuritySeverity.unknown => '?',
    };

Color _severityColor(ThemeData theme, SecuritySeverity severity) =>
    switch (severity) {
      SecuritySeverity.p0 => theme.colorScheme.error,
      SecuritySeverity.p1 => theme.colorScheme.error,
      SecuritySeverity.p2 => theme.colorScheme.tertiary,
      SecuritySeverity.p3 => theme.colorScheme.primary,
      SecuritySeverity.info => theme.colorScheme.outline,
      SecuritySeverity.unknown => theme.colorScheme.outline,
    };
