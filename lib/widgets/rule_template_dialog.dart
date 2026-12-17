import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:material_ui/material_ui.dart';

/// 预置规则模板的当前语言名称。
String ruleTemplateName(Translations t, CustomRuleTemplate template) =>
    switch (template.id) {
      'cleartext_http' => t.rules.tpl_cleartext_http_name,
      'plaintext_ip_url' => t.rules.tpl_plaintext_ip_url_name,
      'js_bridge' => t.rules.tpl_js_bridge_name,
      'pem_asset' => t.rules.tpl_pem_asset_name,
      'keystore_asset' => t.rules.tpl_keystore_asset_name,
      'sqlite_asset' => t.rules.tpl_sqlite_asset_name,
      'native_crypto' => t.rules.tpl_native_crypto_name,
      'fine_location' => t.rules.tpl_fine_location_name,
      _ => template.defaultName,
    };

/// 预置规则模板的当前语言说明。
String ruleTemplateDescription(
  Translations t,
  CustomRuleTemplate template,
) =>
    switch (template.id) {
      'cleartext_http' => t.rules.tpl_cleartext_http_desc,
      'plaintext_ip_url' => t.rules.tpl_plaintext_ip_url_desc,
      'js_bridge' => t.rules.tpl_js_bridge_desc,
      'pem_asset' => t.rules.tpl_pem_asset_desc,
      'keystore_asset' => t.rules.tpl_keystore_asset_desc,
      'sqlite_asset' => t.rules.tpl_sqlite_asset_desc,
      'native_crypto' => t.rules.tpl_native_crypto_desc,
      'fine_location' => t.rules.tpl_fine_location_desc,
      _ => template.defaultDescription,
    };

/// 浏览预置规则模板并选择要加入当前配置的条目。
///
/// 只返回被选中的模板；真正合并 / 落盘由调用方（设置页）负责。模板都是
/// 声明式规则（不执行代码），已在配置中的模板会标出来，重复添加按 id 覆盖。
class RuleTemplateLibraryDialog extends StatefulWidget {
  const RuleTemplateLibraryDialog({
    super.key,
    this.existingRuleIds = const {},
  });

  /// 当前配置里已有规则的 id（用于标记「已在配置中」）。
  final Set<String> existingRuleIds;

  static Future<List<CustomRuleTemplate>?> show(
    BuildContext context, {
    Set<String> existingRuleIds = const {},
  }) {
    return showDialog<List<CustomRuleTemplate>>(
      context: context,
      builder: (_) => RuleTemplateLibraryDialog(
        existingRuleIds: existingRuleIds,
      ),
    );
  }

  @override
  State<RuleTemplateLibraryDialog> createState() =>
      _RuleTemplateLibraryDialogState();
}

class _RuleTemplateLibraryDialogState extends State<RuleTemplateLibraryDialog> {
  final Set<String> _selected = {};

  void _toggle(String id) {
    setState(() {
      if (!_selected.add(id)) _selected.remove(id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final theme = Theme.of(context);
    final templates = CustomRuleTemplates.all;
    final selectedInOrder = [
      for (final template in templates)
        if (_selected.contains(template.id)) template,
    ];

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.auto_fix_high_outlined,
              size: 20, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(child: Text(t.rules.templates_title)),
        ],
      ),
      content: SizedBox(
        width: 620,
        height: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              t.rules.templates_note,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView.separated(
                itemCount: templates.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final template = templates[index];
                  final selected = _selected.contains(template.id);
                  final existing =
                      widget.existingRuleIds.contains(template.ruleId);
                  return InkWell(
                    onTap: () => _toggle(template.id),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Checkbox(
                            value: selected,
                            onChanged: (_) => _toggle(template.id),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        ruleTemplateName(t, template),
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    if (existing)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: theme.colorScheme
                                              .surfaceContainerHighest,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: Text(
                                          t.rules.templates_in_profile,
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(fontSize: 10),
                                        ),
                                      ),
                                    const SizedBox(width: 6),
                                    Text(
                                      template.severity.name.toUpperCase(),
                                      style:
                                          theme.textTheme.labelSmall?.copyWith(
                                        fontSize: 10,
                                        color:
                                            theme.colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  ruleTemplateDescription(t, template),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontSize: 11.5,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                SelectableText(
                                  template.pattern,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontFamily: 'monospace',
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
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t.base.cancel),
        ),
        FilledButton(
          onPressed: selectedInOrder.isEmpty
              ? null
              : () => Navigator.of(context).pop(selectedInOrder),
          child: Text(
            t.rules.templates_add_selected(count: '${selectedInOrder.length}'),
          ),
        ),
      ],
    );
  }
}
