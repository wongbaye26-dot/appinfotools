import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/widgets/copy_icon_button.dart';
import 'package:material_ui/material_ui.dart';

/// 图标目录里的一条记录：可取出的图标候选，或声明了但取不到的条目。
class IconCatalogEntry {
  const IconCatalogEntry({
    required this.path,
    required this.meta,
    this.detail,
    this.selected = false,
    this.onTap,
    this.unresolved = false,
  });

  /// 包内完整路径（或未解析条目在配置里声明的内容），可一键复制。
  final String path;

  /// 一行摘要：格式 / 尺寸或 DPI / 字节数 / 来源等。
  final String meta;

  /// 可选补充说明（如未解析的原因）。
  final String? detail;

  /// 是否当前显示的图标（仅可切换的平台使用）。
  final bool selected;

  /// 点击切换回调；为 `null` 时该行不可切换（iOS 候选是同一图标的不同
  /// 分辨率，不做切换）。
  final VoidCallback? onTap;

  /// 声明了但取不到（如指向 `Assets.car`）；行首用警示标记而不是单选。
  final bool unresolved;
}

/// Android / iOS 共用的「图标目录」卡片。
///
/// 两页的版式、标题、说明与复制入口必须一致：标题 + 条目数量、说明文字，
/// 每行给出「包内完整路径 + 格式/尺寸摘要 + 一键复制」。平台差异只体现在
/// 行首标记与是否可点击切换：
/// - Android：候选按 DPI 分组，点击切换当前显示图标（单选标记）；
/// - iOS：候选是同一图标的不同分辨率，不切换（图片标记，最高分辨率高亮）；
/// - 取不到的条目（`Assets.car` 等）：警示标记 + 原因，仍列出不隐藏。
class IconCatalog extends StatelessWidget {
  const IconCatalog({
    super.key,
    required this.entries,
    required this.hint,
  });

  final List<IconCatalogEntry> entries;

  /// 标题下方的一行说明（平台各自说明候选语义）。
  final String hint;

  @override
  Widget build(BuildContext context) {
    final t = TranslationProvider.of(context).translations;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.image_outlined, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Text(t.icon.catalog_title, style: theme.textTheme.titleSmall),
                const SizedBox(width: 8),
                Text(
                  '${entries.length}',
                  style: theme.textTheme.labelSmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              entries.isEmpty ? t.icon.catalog_empty : hint,
              style: theme.textTheme.labelSmall
                  ?.copyWith(color: scheme.onSurfaceVariant, height: 1.4),
            ),
            if (entries.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final entry in entries) _IconCatalogRow(entry: entry),
            ],
          ],
        ),
      ),
    );
  }
}

class _IconCatalogRow extends StatelessWidget {
  const _IconCatalogRow({required this.entry});

  final IconCatalogEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final Widget leading;
    if (entry.unresolved) {
      leading = Icon(Icons.error_outline, size: 16, color: scheme.error);
    } else if (entry.onTap != null) {
      leading = Icon(
        entry.selected
            ? Icons.radio_button_checked
            : Icons.radio_button_unchecked,
        size: 16,
        color: entry.selected ? scheme.primary : scheme.onSurfaceVariant,
      );
    } else {
      leading = Icon(
        Icons.image_outlined,
        size: 16,
        color: entry.selected ? scheme.primary : scheme.onSurfaceVariant,
      );
    }

    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 2), child: leading),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.path,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontFamilyFallback: ['Menlo', 'Courier'],
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  entry.meta,
                  style: theme.textTheme.labelSmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
                if (entry.detail != null && entry.detail!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    entry.detail!,
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ],
            ),
          ),
          CopyIconButton(text: entry.path, iconSize: 13),
        ],
      ),
    );

    final onTap = entry.onTap;
    if (onTap == null) return row;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: row,
    );
  }
}
