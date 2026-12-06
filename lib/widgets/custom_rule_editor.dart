import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:material_ui/material_ui.dart';

/// 新增/编辑一条自定义规则的对话框。
///
/// 校验直接用 [CustomRule.validate]（正则编译、必填项），所以「界面上能保存」
/// 与「扫描时不会因为坏正则崩」是同一套规则 —— 不存在两处判断。
class CustomRuleEditorDialog extends StatefulWidget {
  const CustomRuleEditorDialog({super.key, this.initial});

  final CustomRule? initial;

  static Future<CustomRule?> show(BuildContext context, {CustomRule? initial}) {
    return showDialog<CustomRule>(
      context: context,
      builder: (_) => CustomRuleEditorDialog(initial: initial),
    );
  }

  @override
  State<CustomRuleEditorDialog> createState() => _CustomRuleEditorDialogState();
}

class _CustomRuleEditorDialogState extends State<CustomRuleEditorDialog> {
  late final TextEditingController _name;
  late final TextEditingController _pattern;
  late final TextEditingController _description;
  late CustomRuleKind _kind;
  late SecuritySeverity _severity;
  late bool _enabled;
  String? _error;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _name = TextEditingController(text: initial?.name ?? '');
    _pattern = TextEditingController(text: initial?.pattern ?? '');
    _description = TextEditingController(text: initial?.description ?? '');
    _kind = initial?.kind ?? CustomRuleKind.textContent;
    _severity = initial?.severity ?? SecuritySeverity.info;
    _enabled = initial?.enabled ?? true;
  }

  @override
  void dispose() {
    _name.dispose();
    _pattern.dispose();
    _description.dispose();
    super.dispose();
  }

  void _save() {
    final rule = CustomRule(
      // 编辑时复用原 id；新建时用「时间戳 + 名称」保证唯一且可读。
      id: widget.initial?.id ??
          '${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}-'
              '${_slug(_name.text)}',
      name: _name.text.trim(),
      description: _description.text.trim(),
      kind: _kind,
      pattern: _pattern.text.trim(),
      severity: _severity,
      category: widget.initial?.category ?? SecurityCategory.other,
      enabled: _enabled,
    );
    try {
      rule.validate();
    } on CustomRuleException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    Navigator.of(context).pop(rule);
  }

  static String _slug(String name) {
    final normalized = name
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\u4e00-\u9fff]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return normalized.isEmpty ? 'rule' : normalized;
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return AlertDialog(
      title: Text(
          widget.initial == null ? t.rules.editor_add : t.rules.editor_edit),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<CustomRuleKind>(
                initialValue: _kind,
                decoration: InputDecoration(labelText: t.rules.editor_kind),
                items: [
                  for (final kind in CustomRuleKind.values)
                    DropdownMenuItem(value: kind, child: Text(kind.label)),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _kind = value);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _name,
                decoration: InputDecoration(labelText: t.rules.editor_name),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _pattern,
                style: const TextStyle(fontFamily: 'monospace'),
                decoration: InputDecoration(
                  labelText: t.rules.editor_pattern,
                  helperText: t.rules.editor_pattern_hint,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _description,
                maxLines: 2,
                decoration:
                    InputDecoration(labelText: t.rules.editor_description),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<SecuritySeverity>(
                initialValue: _severity,
                decoration: InputDecoration(labelText: t.rules.editor_severity),
                items: [
                  for (final severity in SecuritySeverity.values)
                    DropdownMenuItem(
                      value: severity,
                      child: Text(severity.name),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _severity = value);
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _enabled,
                title: Text(t.rules.editor_enabled),
                onChanged: (value) => setState(() => _enabled = value),
              ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t.base.cancel),
        ),
        FilledButton(onPressed: _save, child: Text(t.rules.editor_save)),
      ],
    );
  }
}
