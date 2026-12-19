import 'package:analysis_model/analysis_model.dart';
import 'package:material_ui/material_ui.dart';

import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/widgets/copy_icon_button.dart';

/// SBOM 组件清单（GUI 侧）。
///
/// 之前只有 CLI 能导出 CycloneDX / SPDX，界面里看不到组件是什么、版本从哪
/// 来的。这里把同一份 `Component` 列表画出来：名称、版本、识别方式与置信度、
/// 许可证声明、purl。识别方式是**已有数据**（`identification`/`confidence`/
/// `sourceArtifacts`），不是猜的；许可证列只显示包内清单声明的原文，没有
/// 声明时显示 `—`，并明确标注「不是法律结论」。
/// 导出仍走「导出报告」对话框，避免两套导出逻辑。
class SbomPanel extends StatefulWidget {
  const SbomPanel({
    super.key,
    required this.components,
    this.onExportCycloneDx,
    this.onExportSpdx,
  });

  final List<Component> components;

  /// 「导出 CycloneDX / SPDX」的入口。为 null 时不画按钮 —— 面板自己不知道
  /// 分析结果与安装包路径，导出必须由页面注入，不能在这里假装能导出。
  final VoidCallback? onExportCycloneDx;
  final VoidCallback? onExportSpdx;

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
                (c.purl ?? '').toLowerCase().contains(query) ||
                c.licenses.any((l) => l.toLowerCase().contains(query)))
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
                if (widget.onExportCycloneDx != null) ...[
                  const SizedBox(width: 10),
                  TextButton.icon(
                    onPressed: widget.onExportCycloneDx,
                    icon: const Icon(Icons.file_download_outlined, size: 15),
                    label: Text(t.sbom_ui.export_cyclonedx),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(0, 30),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ],
                if (widget.onExportSpdx != null)
                  TextButton.icon(
                    onPressed: widget.onExportSpdx,
                    icon: const Icon(Icons.file_download_outlined, size: 15),
                    label: Text(t.sbom_ui.export_spdx),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(0, 30),
                      visualDensity: VisualDensity.compact,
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.sbom_ui.hint,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 11,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        t.sbom_ui.license_note,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 10.5,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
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
                    flex: 3,
                    child: Text(t.sbom_ui.column_source,
                        style: _headerStyle(theme))),
                Expanded(
                    flex: 3,
                    child: Text(t.sbom_ui.column_license,
                        style: _headerStyle(theme))),
                Expanded(
                    flex: 5,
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
              InkWell(
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => _ComponentDetailDialog(component: component),
                ),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 4,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                component.name,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            CopyIconButton(text: component.name, iconSize: 12),
                          ],
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                component.version ?? '—',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontFamily: 'monospace',
                                  fontSize: 11.5,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            if (component.version != null)
                              CopyIconButton(
                                  text: component.version!, iconSize: 12),
                          ],
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: _SourceCell(component: component, t: t),
                      ),
                      Expanded(
                        flex: 3,
                        child: Text(
                          component.licenses.isEmpty
                              ? '—'
                              : component.licenses.join(', '),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 2,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 11,
                            color: theme.colorScheme.onSurfaceVariant,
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
                                component.purl ?? '—',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontFamily: 'monospace',
                                  fontSize: 11,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            if (component.purl != null)
                              CopyIconButton(
                                  text: component.purl!, iconSize: 12),
                          ],
                        ),
                      ),
                    ],
                  ),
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

  static String methodLabel(
      Translations t, ComponentIdentificationMethod method) {
    switch (method) {
      case ComponentIdentificationMethod.ruleMatch:
        return t.sbom_ui.method_rule_match;
      case ComponentIdentificationMethod.frameworkBundle:
        return t.sbom_ui.method_framework_bundle;
      case ComponentIdentificationMethod.manifestName:
        return t.sbom_ui.method_manifest_name;
      case ComponentIdentificationMethod.mavenPom:
        return t.sbom_ui.method_maven_pom;
      case ComponentIdentificationMethod.dexPackage:
        return t.sbom_ui.method_dex_package;
      case ComponentIdentificationMethod.nativeLibrary:
        return t.sbom_ui.method_native_library;
      case ComponentIdentificationMethod.componentClass:
        return t.sbom_ui.method_component_class;
      case ComponentIdentificationMethod.userImport:
        return t.sbom_ui.method_user_import;
    }
  }

  static String confidenceLabel(
      Translations t, ComponentConfidence confidence) {
    switch (confidence) {
      case ComponentConfidence.high:
        return t.sbom_ui.confidence_high;
      case ComponentConfidence.medium:
        return t.sbom_ui.confidence_medium;
      case ComponentConfidence.low:
        return t.sbom_ui.confidence_low;
      case ComponentConfidence.unknown:
        return t.sbom_ui.confidence_unknown;
    }
  }

  TextStyle _headerStyle(ThemeData theme) =>
      theme.textTheme.labelSmall!.copyWith(
        letterSpacing: 0.6,
        color: theme.colorScheme.onSurfaceVariant,
      );
}

/// 识别方式 + 置信度。来源路径作为 tooltip，避免再把第四列塞满。
class _SourceCell extends StatelessWidget {
  const _SourceCell({required this.component, required this.t});

  final Component component;
  final Translations t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final method = component.identification;
    final label = method == null ? '—' : _SbomPanelState.methodLabel(t, method);
    final confidence = component.confidence;
    final color = switch (confidence) {
      ComponentConfidence.high => theme.colorScheme.primary,
      ComponentConfidence.medium => theme.colorScheme.tertiary,
      ComponentConfidence.low => theme.colorScheme.onSurfaceVariant,
      ComponentConfidence.unknown => theme.colorScheme.outline,
    };

    final cell = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            '$label · ${_SbomPanelState.confidenceLabel(t, confidence)}',
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 11,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );

    if (component.sourceArtifacts.isEmpty) return cell;
    return Tooltip(
      message: component.sourceArtifacts.join('\n'),
      child: cell,
    );
  }
}

/// 组件详情弹窗：把 `Component` 上已证实的字段摊开。
///
/// 只显示模型里真有值的字段；没有的写 `—`，不推导「可能是什么」。
class _ComponentDetailDialog extends StatelessWidget {
  const _ComponentDetailDialog({required this.component});

  final Component component;

  @override
  Widget build(BuildContext context) {
    final t = TranslationProvider.of(context).translations;
    final theme = Theme.of(context);
    final identification = component.identification;

    return AlertDialog(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(component.name, style: theme.textTheme.titleMedium),
          const SizedBox(height: 2),
          SelectableText(
            component.purl ?? t.sbom_ui.details_none,
            style: theme.textTheme.bodySmall?.copyWith(
              fontFamily: 'monospace',
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _kv(theme, t.sbom_ui.details_identifier,
                  '${component.ecosystem.purlType}: ${component.id}'),
              _kv(theme, t.sbom_ui.column_version,
                  component.version ?? t.sbom_ui.details_none),
              _kv(
                theme,
                t.sbom_ui.column_source,
                identification == null
                    ? t.sbom_ui.details_none
                    : '${_SbomPanelState.methodLabel(t, identification)} · '
                        '${_SbomPanelState.confidenceLabel(t, component.confidence)}',
              ),
              _kv(theme, t.sbom_ui.details_supplier,
                  component.supplier ?? t.sbom_ui.details_none),
              _kv(
                theme,
                t.sbom_ui.column_license,
                component.licenses.isEmpty
                    ? t.sbom_ui.details_none
                    : component.licenses.join('\n'),
              ),
              if (component.hashes.isNotEmpty)
                _kv(
                  theme,
                  t.sbom_ui.details_hashes,
                  component.hashes.entries
                      .map((e) => '${e.key}: ${e.value}')
                      .join('\n'),
                ),
              if (component.sourceArtifacts.isNotEmpty)
                _kv(theme, t.sbom_ui.details_sources,
                    component.sourceArtifacts.join('\n')),
              if (component.relations.isNotEmpty)
                _kv(
                  theme,
                  t.sbom_ui.details_relations,
                  component.relations.entries
                      .map((e) =>
                          '${_relationLabel(t, e.key)}: ${e.value.length}')
                      .join(' · '),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t.sbom_ui.details_close),
        ),
      ],
    );
  }

  Widget _kv(ThemeData theme, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
            ),
          ),
          CopyIconButton(text: value, iconSize: 12),
        ],
      ),
    );
  }

  static String _relationLabel(Translations t, ComponentRelationType type) {
    switch (type) {
      case ComponentRelationType.contains:
        return t.sbom_ui.relation_contains;
      case ComponentRelationType.dependsOn:
        return t.sbom_ui.relation_depends_on;
      case ComponentRelationType.evidencedBy:
        return t.sbom_ui.relation_evidenced_by;
    }
  }
}
