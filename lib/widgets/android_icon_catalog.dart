import 'package:apk_info_tool/apkparser/apk_info.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/widgets/copy_icon_button.dart';
import 'package:material_ui/material_ui.dart';

/// Android 图标目录：列出安装包里的全部图标候选。
///
/// 此前 Android 侧的候选只藏在 Hero 图标的右键菜单里，界面上看不到图标
/// 来自哪些目录（如 `res/mipmap-xxxhdpi-v4/`）；iOS 侧有「图标」文本卡，
/// 这里把同样的信息以可点选的列表呈现：
/// - 每行给出包内完整路径（目录 + 文件名）、格式与 DPI、复制按钮；
/// - 点击某一行切换当前显示的图标（与右键菜单里的「切换图标」等价）。
class AndroidIconCatalog extends StatelessWidget {
  const AndroidIconCatalog({
    super.key,
    required this.candidates,
    required this.selectedIndex,
    required this.onSelect,
  });

  final List<IconCandidate> candidates;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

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
                  '${candidates.length}',
                  style: theme.textTheme.labelSmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              candidates.isEmpty ? t.icon.catalog_empty : t.icon.catalog_hint,
              style: theme.textTheme.labelSmall
                  ?.copyWith(color: scheme.onSurfaceVariant, height: 1.4),
            ),
            if (candidates.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (var i = 0; i < candidates.length; i++)
                _IconCandidateRow(
                  candidate: candidates[i],
                  selected: i == selectedIndex,
                  onTap: () => onSelect(i),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _IconCandidateRow extends StatelessWidget {
  const _IconCandidateRow({
    required this.candidate,
    required this.selected,
    required this.onTap,
  });

  final IconCandidate candidate;
  final bool selected;
  final VoidCallback onTap;

  /// 「PNG (xxxhdpi)」/「XML 矢量图 (anydpi)」。
  String _formatLabel(Translations t) {
    final dpi = candidate.dpiLabel ?? '?';
    if (candidate.type == IconCandidateType.xmlVector) {
      return t.icon.vector_label(dpi: dpi);
    }
    final name = candidate.path.split('/').last;
    final ext = name.contains('.')
        ? name.substring(name.lastIndexOf('.') + 1).toUpperCase()
        : '?';
    return t.icon.bitmap_label(format: ext, dpi: dpi);
  }

  @override
  Widget build(BuildContext context) {
    final t = TranslationProvider.of(context).translations;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                selected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                size: 16,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    candidate.path,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontFamilyFallback: ['Menlo', 'Courier'],
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _formatLabel(t),
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            CopyIconButton(text: candidate.path, iconSize: 13),
          ],
        ),
      ),
    );
  }
}
