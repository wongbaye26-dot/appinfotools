import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/utils/analysis_report.dart';
import 'package:apk_info_tool/widgets/copy_icon_button.dart';
import 'package:material_ui/material_ui.dart';

/// 静态网络线索卡：域名 / IPv4 / IPv6 / URL / WebSocket。
///
/// 只展示包里写了什么；**不表示运行时访问过**。措辞和布局都守住这条边界。
/// 去混淆候选单独列出并标注解码方式 —— 它们是**推导**，不是字面事实。
class NetworkCluesCard extends StatelessWidget {
  final NetworkFacts network;

  const NetworkCluesCard({super.key, required this.network});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tr = TranslationProvider.of(context).translations;
    final clues = network.clues;
    final derived = network.derivedClues;
    if (clues.isEmpty && derived.isEmpty) return const SizedBox.shrink();

    final counts = <NetworkClueType, int>{};
    for (final clue in clues) {
      counts[clue.type] = (counts[clue.type] ?? 0) + 1;
    }

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.language,
                    size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    clues.isNotEmpty
                        ? tr.security.network_clues_title(count: clues.length)
                        : tr.security
                            .network_derived_title(count: derived.length),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => _NetworkCluesDialog(network: network),
                  ),
                  child: Text(tr.security.network_clues_view_all),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final entry in counts.entries)
                  _chip(
                    theme,
                    '${AnalysisReport.networkClueTypeLabel(entry.key.name, tr)} '
                    '${entry.value}',
                  ),
                if (derived.isNotEmpty && clues.isNotEmpty)
                  _chip(
                    theme,
                    tr.security.network_derived_title(count: derived.length),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              tr.security.network_clues_limitation,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(ThemeData theme, String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        child: Text(text, style: theme.textTheme.labelSmall),
      );
}

class _NetworkCluesDialog extends StatelessWidget {
  final NetworkFacts network;

  const _NetworkCluesDialog({required this.network});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tr = TranslationProvider.of(context).translations;
    final clues = network.clues;
    final derived = network.derivedClues;
    final rows = <Widget>[
      for (final clue in clues) _clueRow(theme, tr, clue),
      if (derived.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          child: Text(
            tr.security.network_derived_title(count: derived.length),
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            tr.security.network_derived_note,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        for (final clue in derived) _derivedRow(theme, tr, clue),
      ],
    ];
    return AlertDialog(
      title: Text(
        clues.isNotEmpty
            ? tr.security.network_clues_title(count: clues.length)
            : tr.security.network_derived_title(count: derived.length),
      ),
      content: SizedBox(
        width: 900,
        height: 560,
        child: ListView.separated(
          itemCount: rows.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (context, index) => rows[index],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr.security.evidence_center_close),
        ),
      ],
    );
  }

  Widget _clueRow(ThemeData theme, Translations tr, NetworkClue clue) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 92,
              child: Text(
                AnalysisReport.networkClueTypeLabel(clue.type.name, tr),
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Expanded(
              flex: 5,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SelectableText(
                      clue.value,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  CopyIconButton(text: clue.value, iconSize: 12),
                ],
              ),
            ),
            Expanded(
              flex: 3,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SelectableText(
                      clue.sourcePath ?? '—',
                      maxLines: 2,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                  if (clue.sourcePath != null)
                    CopyIconButton(text: clue.sourcePath!, iconSize: 12),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _derivedRow(
    ThemeData theme,
    Translations tr,
    DerivedNetworkClue clue,
  ) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 92,
              child: Text(
                AnalysisReport.networkClueTypeLabel(clue.type.name, tr),
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Expanded(
              flex: 5,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SelectableText(
                      clue.value,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  CopyIconButton(text: clue.value, iconSize: 12),
                ],
              ),
            ),
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    AnalysisReport.networkDecodeEncodingLabel(
                      clue.encoding.name,
                      tr,
                    ),
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (clue.sourcePath != null)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: SelectableText(
                            clue.sourcePath!,
                            maxLines: 2,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontFamily: 'monospace',
                            ),
                          ),
                        ),
                        CopyIconButton(text: clue.sourcePath!, iconSize: 12),
                      ],
                    ),
                  Text(
                    clue.sourceSnippet,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
}
