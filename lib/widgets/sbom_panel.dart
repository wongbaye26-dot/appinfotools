import 'package:analysis_model/analysis_model.dart';
import 'package:flutter/material.dart';

import 'package:apk_info_tool/gen/strings.g.dart';

/// SBOM 组件清单（GUI 侧）。
///
/// 之前只有 CLI 能导出 CycloneDX / SPDX，界面里看不到组件是什么、版本从哪
/// 来的。这里把同一份 `Component` 列表画出来：名称、版本、purl、识别方式，
/// 导出仍走「导出报告」对话框，避免两套导出逻辑。
class SbomPanel extends StatefulWidget {
  const SbomPanel({super.key, required this.components});

  final List<Component> components;

  @override
  State<SbomPanel> createState() => _SbomPanelState();
}

class _SbomPanelState extends State<SbomPanel> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = TranslationProvider.of(context).translations;
    final theme = Theme.of(context);

    final byEcosystem = <ComponentEcosystem, int>{};
    for (final component in widget.components) {
      byEcosystem[component.ecosystem] =
          (byEcosystem[component.ecosystem] ?? 0) + 1;
    }

    final query = _controller.text.trim().toLowerCase();
    final shown = query.isEmpty
        ? widget.components
        : widget.components
            .where((c) =>
                c.name.toLowerCase().contains(query) ||
                (c.purl ?? '').toLowerCase().contains(query))
            .toList(growable: false);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                Icon(Icons.inventory_2_outlined,
                    size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    t.sbom_ui.summary(count: '${widget.components.length}'),
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                for (final entry in byEcosystem.entries)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '${entry.key.purlType} ${entry.value}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 10.5,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Row(
              children: [
                SizedBox(
                  width: 260,
                  height: 34,
                  child: TextField(
                    controller: _controller,
                    onChanged: (_) => setState(() {}),
                    style: theme.textTheme.bodySmall,
                    decoration: InputDecoration(
                      hintText: t.sbom_ui.filter_hint,
                      prefixIcon: const Icon(Icons.search, size: 16),
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    t.sbom_ui.hint,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 11,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Container(
            color: theme.colorScheme.surfaceContainerHighest
                .withValues(alpha: 0.35),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Expanded(
                    flex: 4,
                    child: Text(t.sbom_ui.column_name,
                        style: _headerStyle(theme))),
                Expanded(
                    flex: 2,
                    child: Text(t.sbom_ui.column_version,
                        style: _headerStyle(theme))),
                Expanded(
                    flex: 6,
                    child: Text(t.sbom_ui.column_purl,
                        style: _headerStyle(theme))),
              ],
            ),
          ),
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text(t.sbom_ui.no_match, style: theme.textTheme.bodySmall),
            )
          else
            for (final component in shown.take(300))
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 4,
                      child: Text(
                        component.name,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        component.version ?? '—',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFamily: 'monospace',
                          fontSize: 11.5,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 6,
                      child: SelectableText(
                        component.purl ?? '—',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          if (shown.length > 300)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                t.sbom_ui.truncated(count: '${shown.length}'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }

  TextStyle _headerStyle(ThemeData theme) =>
      theme.textTheme.labelSmall!.copyWith(
        letterSpacing: 0.6,
        color: theme.colorScheme.onSurfaceVariant,
      );
}
