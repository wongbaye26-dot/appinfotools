import 'package:material_ui/material_ui.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/utils/ios_dynamic_library_catalog.dart';
import 'package:apk_info_tool/widgets/copy_icon_button.dart';

/// iOS 动态库识别：主可执行文件的 `LC_LOAD_DYLIB` 依赖。
///
/// 名字匹配是启发式，所以每个命中都带「已知 SDK 的说明」与来源链接，
/// 未命中的三方库单独列出而不隐藏。
class IosDynamicLibrariesPanel extends StatefulWidget {
  const IosDynamicLibrariesPanel({super.key, required this.paths});

  /// 去重后的依赖路径（按出现顺序）。
  final List<String> paths;

  @override
  State<IosDynamicLibrariesPanel> createState() =>
      _IosDynamicLibrariesPanelState();
}

class _IosDynamicLibrariesPanelState extends State<IosDynamicLibrariesPanel> {
  bool _showSystem = false;

  @override
  Widget build(BuildContext context) {
    final t = TranslationProvider.of(context).translations;
    final theme = Theme.of(context);

    final resolved = widget.paths
        .map((path) => IosDylibCatalog.resolve(path))
        .toList(growable: false);
    final app = resolved.where((e) => e.kind == IosDylibKind.app).toList();
    final system =
        resolved.where((e) => e.kind == IosDylibKind.system).toList();
    final thirdParty =
        resolved.where((e) => e.kind == IosDylibKind.thirdParty).toList();
    final identified = thirdParty.where((e) => e.entry != null).toList();

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                Icon(Icons.layers_outlined,
                    size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    t.ios_libs.summary(
                      total: '${resolved.length}',
                      thirdParty: '${thirdParty.length}',
                      system: '${system.length}',
                      identified: '${identified.length}',
                    ),
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Row(
              children: [
                Icon(Icons.info_outline,
                    size: 14, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    t.ios_libs.hint,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (thirdParty.isNotEmpty) ...[
            const Divider(height: 1),
            for (final lib in thirdParty) _DylibRow(lib: lib),
          ],
          if (thirdParty.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(t.ios_libs.no_third_party,
                    style: theme.textTheme.bodySmall),
              ),
            ),
          if (app.isNotEmpty) ...[
            const Divider(height: 1),
            for (final lib in app) _DylibRow(lib: lib, muted: true),
          ],
          if (system.isNotEmpty) ...[
            const Divider(height: 1),
            InkWell(
              onTap: () => setState(() => _showSystem = !_showSystem),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    Icon(
                      _showSystem
                          ? Icons.keyboard_arrow_down
                          : Icons.keyboard_arrow_right,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      t.ios_libs.system_section(count: '${system.length}'),
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
            if (_showSystem)
              for (final lib in system)
                Padding(
                  padding: const EdgeInsets.fromLTRB(40, 2, 16, 2),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      lib.path,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
            const SizedBox(height: 6),
          ],
        ],
      ),
    );
  }
}

class _DylibRow extends StatelessWidget {
  const _DylibRow({required this.lib, this.muted = false});

  final IosDylibMatch lib;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final t = TranslationProvider.of(context).translations;
    final theme = Theme.of(context);
    final known = lib.entry != null;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: (known
                      ? theme.colorScheme.primary
                      : theme.colorScheme.outline)
                  .withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Text(
              lib.label.characters.first.toUpperCase(),
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: known
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        lib.label,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                    if (known) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color:
                              theme.colorScheme.primary.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          lib.entry!.vendor,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 9.5,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: SelectableText(
                        lib.path,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    CopyIconButton(text: lib.path, iconSize: 12),
                  ],
                ),
                if (known) ...[
                  const SizedBox(height: 4),
                  Text(
                    lib.entry!.description,
                    style: theme.textTheme.bodySmall?.copyWith(
                      height: 1.4,
                      fontSize: 11.5,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (lib.entry!.url != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: SelectableText(
                        lib.entry!.url!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 11,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                ],
                if (!known && !muted) ...[
                  const SizedBox(height: 2),
                  Text(
                    t.ios_libs.unknown,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 11,
                      fontStyle: FontStyle.italic,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
