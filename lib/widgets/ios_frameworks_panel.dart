import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/ipaparser/ipa_analysis.dart';
import 'package:apk_info_tool/widgets/copy_icon_button.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ipa_parser/ipa_parser.dart' show IosBundleKind;

/// IPA 内的嵌套 bundle 表格。
///
/// 原型里这一页是「数量 + 一段文本」，读到第五个框架就分不清哪个是扩展、
/// 哪个是动态库。这里按类型分组，并把「解析失败」和「字节未保留」如实
/// 标出来 —— 它们决定了安全扫描覆盖了多少个二进制。
class IosFrameworksPanel extends StatefulWidget {
  const IosFrameworksPanel({super.key, required this.bundles});

  final List<IosNestedBinary> bundles;

  @override
  State<IosFrameworksPanel> createState() => _IosFrameworksPanelState();
}

class _IosFrameworksPanelState extends State<IosFrameworksPanel> {
  IosBundleKind? _filter;

  @override
  Widget build(BuildContext context) {
    final t = TranslationProvider.of(context).translations;
    final theme = Theme.of(context);
    final bundles = widget.bundles;

    if (bundles.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(t.ios_frameworks.empty, style: theme.textTheme.bodySmall),
        ),
      );
    }

    final counts = <IosBundleKind, int>{};
    for (final bundle in bundles) {
      counts[bundle.kind] = (counts[bundle.kind] ?? 0) + 1;
    }
    final shown = _filter == null
        ? bundles
        : bundles.where((b) => b.kind == _filter).toList(growable: false);
    final failed = bundles.where((b) => b.macho == null).length;
    final noBytes = bundles
        .where((b) => b.macho != null && (b.bytes == null || b.bytes!.isEmpty))
        .length;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                Icon(Icons.view_in_ar_outlined,
                    size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    t.ios_frameworks.summary(count: '${bundles.length}'),
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                if (failed > 0 || noBytes > 0)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.error.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      t.ios_frameworks
                          .coverage_gap(failed: '$failed', noBytes: '$noBytes'),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.error,
                        fontSize: 10.5,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _KindChip(
                  label:
                      t.ios_frameworks.filter_all(count: '${bundles.length}'),
                  selected: _filter == null,
                  onTap: () => setState(() => _filter = null),
                ),
                for (final entry in counts.entries)
                  _KindChip(
                    label: '${_kindLabel(t, entry.key)} ${entry.value}',
                    selected: _filter == entry.key,
                    onTap: () => setState(() =>
                        _filter = _filter == entry.key ? null : entry.key),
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
                    flex: 3,
                    child: Text(t.ios_frameworks.column_bundle,
                        style: _headerStyle(theme))),
                Expanded(
                    flex: 4,
                    child: Text(t.ios_frameworks.column_path,
                        style: _headerStyle(theme))),
                Expanded(
                    flex: 2,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Text(t.ios_frameworks.column_status,
                          style: _headerStyle(theme)),
                    )),
              ],
            ),
          ),
          for (final bundle in shown) _BundleRow(bundle: bundle),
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

class _BundleRow extends StatelessWidget {
  const _BundleRow({required this.bundle});

  final IosNestedBinary bundle;

  @override
  Widget build(BuildContext context) {
    final t = TranslationProvider.of(context).translations;
    final theme = Theme.of(context);
    final parsed = bundle.macho != null;
    final hasBytes = bundle.bytes != null && bundle.bytes!.isNotEmpty;
    final name = bundle.bundleIdentifier ?? bundle.bundlePath.split('/').last;

    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                name,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  fontSize: 12.5,
                ),
              ),
            ),
            CopyIconButton(text: name, iconSize: 13),
            const SizedBox(width: 2),
            Text(
              _kindLabel(t, bundle.kind),
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 10,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        if (bundle.shortVersion != null)
          Text(
            'v${bundle.shortVersion}',
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 11,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );

    final middle = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: SelectableText(
            bundle.path,
            style: theme.textTheme.bodySmall?.copyWith(
              fontFamily: 'monospace',
              fontSize: 11,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        CopyIconButton(text: bundle.path, iconSize: 12),
      ],
    );

    final status = Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _StatusBadge(
          label: parsed
              ? (hasBytes
                  ? t.ios_frameworks.status_parsed
                  : t.ios_frameworks.status_no_bytes)
              : t.ios_frameworks.status_failed,
          color: parsed
              ? (hasBytes
                  ? theme.colorScheme.primary
                  : theme.colorScheme.tertiary)
              : theme.colorScheme.error,
        ),
        if (!parsed && bundle.failure != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              bundle.failure!,
              textAlign: TextAlign.right,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 10.5,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 3, child: left),
          Expanded(flex: 4, child: middle),
          Expanded(
            flex: 2,
            child: Align(alignment: Alignment.topRight, child: status),
          ),
        ],
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _KindChip extends StatelessWidget {
  const _KindChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? theme.colorScheme.primary.withValues(alpha: 0.14)
              : null,
          border: Border.all(
            color: selected
                ? theme.colorScheme.primary.withValues(alpha: 0.5)
                : theme.dividerColor,
          ),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            fontSize: 11,
            color: selected
                ? theme.colorScheme.primary
                : theme.colorScheme.onSurfaceVariant,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}

String _kindLabel(Translations t, IosBundleKind kind) => switch (kind) {
      IosBundleKind.mainApp => t.ios_frameworks.kind_main_app,
      IosBundleKind.appExtension => t.ios_frameworks.kind_extension,
      IosBundleKind.watchApp => t.ios_frameworks.kind_watch,
      IosBundleKind.nestedApp => t.ios_frameworks.kind_nested_app,
      IosBundleKind.framework => t.ios_frameworks.kind_framework,
      IosBundleKind.dylib => t.ios_frameworks.kind_dylib,
    };
