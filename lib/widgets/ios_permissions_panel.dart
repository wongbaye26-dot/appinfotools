import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/utils/ios_permission_catalog.dart';

/// iOS 权限（用途说明）表格。
///
/// 版式对齐 Android 的权限表：左侧是用途键，中间是开发者填写的说明与
/// 分类，右侧是本工具的风险判断。故意不把「声明了用途说明」说成
/// 「应用确实访问了该数据」——那是隐私审计规则的事。
class IosPermissionsPanel extends StatefulWidget {
  const IosPermissionsPanel({super.key, required this.descriptions});

  final Map<String, String> descriptions;

  @override
  State<IosPermissionsPanel> createState() => _IosPermissionsPanelState();
}

class _IosPermissionsPanelState extends State<IosPermissionsPanel> {
  IosPrivacyRisk? _filter;
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  List<String> get _keys {
    final query = _controller.text.trim().toLowerCase();
    final keys = widget.descriptions.keys.where((key) {
      final entry = IosPermissionCatalog.of(key);
      if (_filter != null && entry.risk != _filter) return false;
      if (query.isEmpty) return true;
      final desc = widget.descriptions[key] ?? '';
      return key.toLowerCase().contains(query) ||
          desc.toLowerCase().contains(query);
    }).toList();
    keys.sort((a, b) {
      final risk = IosPermissionCatalog.riskOrder(
              IosPermissionCatalog.of(a).risk)
          .compareTo(
              IosPermissionCatalog.riskOrder(IosPermissionCatalog.of(b).risk));
      return risk != 0 ? risk : a.compareTo(b);
    });
    return keys;
  }

  @override
  Widget build(BuildContext context) {
    final t = TranslationProvider.of(context).translations;
    final theme = Theme.of(context);
    final keys = _keys;
    final total = widget.descriptions.length;
    final counts = <IosPrivacyRisk, int>{};
    for (final key in widget.descriptions.keys) {
      final risk = IosPermissionCatalog.of(key).risk;
      counts[risk] = (counts[risk] ?? 0) + 1;
    }

    if (total == 0) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(Icons.shield_outlined,
                  size: 18, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  t.ios_perm.empty,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Row(
              children: [
                SizedBox(
                  width: 240,
                  height: 34,
                  child: TextField(
                    controller: _controller,
                    onChanged: (_) => setState(() {}),
                    style: theme.textTheme.bodySmall,
                    decoration: InputDecoration(
                      hintText: t.ios_perm.filter_hint,
                      prefixIcon: const Icon(Icons.search, size: 16),
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  t.ios_perm.count(count: '$total'),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: _allText(t)));
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(t.ios_perm.copied)));
                  },
                  icon: const Icon(Icons.copy_all_outlined, size: 16),
                  label: Text(t.ios_perm.copy_all),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Wrap(
              spacing: 6,
              children: [
                _RiskFilter(
                  label: t.ios_perm.filter_all(count: '$total'),
                  selected: _filter == null,
                  onTap: () => setState(() => _filter = null),
                ),
                for (final risk in const [
                  IosPrivacyRisk.high,
                  IosPrivacyRisk.sensitive,
                  IosPrivacyRisk.normal,
                  IosPrivacyRisk.unknown,
                ])
                  if ((counts[risk] ?? 0) > 0)
                    _RiskFilter(
                      label: '${_riskLabel(t, risk)} ${counts[risk]}',
                      selected: _filter == risk,
                      tone: _riskColor(theme, risk),
                      onTap: () => setState(
                          () => _filter = _filter == risk ? null : risk),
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
                    child: Text(t.ios_perm.column_permission,
                        style: _headerStyle(theme))),
                Expanded(
                    flex: 6,
                    child: Text(t.ios_perm.column_description,
                        style: _headerStyle(theme))),
                Expanded(
                  flex: 3,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text(t.ios_perm.column_risk,
                        style: _headerStyle(theme)),
                  ),
                ),
              ],
            ),
          ),
          if (keys.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child:
                  Text(t.ios_perm.no_match, style: theme.textTheme.bodySmall),
            )
          else
            for (final key in keys) ...[
              _IosPermissionRow(
                permissionKey: key,
                description: widget.descriptions[key],
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
            ],
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Row(
              children: [
                Icon(Icons.info_outline,
                    size: 14, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    t.ios_perm.note,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ],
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

  String _allText(Translations t) => widget.descriptions.entries
      .map((e) =>
          '${e.key}\n${IosPermissionCatalog.shortName(e.key)}\n${e.value}')
      .join('\n\n');
}

class _IosPermissionRow extends StatelessWidget {
  const _IosPermissionRow({
    required this.permissionKey,
    required this.description,
  });

  final String permissionKey;
  final String? description;

  @override
  Widget build(BuildContext context) {
    final t = TranslationProvider.of(context).translations;
    final theme = Theme.of(context);
    final entry = IosPermissionCatalog.of(permissionKey);
    final wide = MediaQuery.sizeOf(context).width >= 640;
    // 空字符串等同于没写：Info.plist 里 `""` 不构成有效理由，展示时要
    // 明确说「没填写」，而不是留一行空白让人以为是渲染问题。
    final purpose = description?.trim();
    final hasPurpose = purpose != null && purpose.isNotEmpty;

    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          permissionKey,
          style: theme.textTheme.bodySmall?.copyWith(
            fontFamily: 'monospace',
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          _categoryLabel(t, entry.categoryId),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontSize: 11,
          ),
        ),
      ],
    );

    final middle = Text(
      hasPurpose ? purpose : t.ios_perm.no_description,
      style: theme.textTheme.bodySmall?.copyWith(
        color: hasPurpose ? null : theme.colorScheme.onSurfaceVariant,
        height: 1.45,
        fontStyle: hasPurpose ? null : FontStyle.italic,
      ),
    );

    final right = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: _riskColor(theme, entry.risk).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            _riskLabel(t, entry.risk),
            style: theme.textTheme.labelSmall?.copyWith(
              color: _riskColor(theme, entry.risk),
              fontWeight: FontWeight.w600,
              fontSize: 10.5,
            ),
          ),
        ),
        const SizedBox(width: 6),
        IconButton(
          tooltip: t.ios_perm.copy_one,
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.copy_outlined, size: 15),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: permissionKey));
            if (!context.mounted) return;
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(t.ios_perm.copied)));
          },
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: left),
                Expanded(flex: 6, child: middle),
                Expanded(
                  flex: 3,
                  child: Align(alignment: Alignment.topRight, child: right),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [Expanded(child: left), right],
                ),
                const SizedBox(height: 6),
                middle,
              ],
            ),
    );
  }
}

class _RiskFilter extends StatelessWidget {
  const _RiskFilter({
    required this.label,
    required this.selected,
    required this.onTap,
    this.tone,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? tone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = tone ?? theme.colorScheme.primary;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.14) : null,
          border: Border.all(
            color: selected ? color.withValues(alpha: 0.5) : theme.dividerColor,
          ),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: selected ? color : theme.colorScheme.onSurfaceVariant,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            fontSize: 11,
          ),
        ),
      ),
    );
  }
}

String _riskLabel(Translations t, IosPrivacyRisk risk) => switch (risk) {
      IosPrivacyRisk.high => t.ios_perm.risk_high,
      IosPrivacyRisk.sensitive => t.ios_perm.risk_sensitive,
      IosPrivacyRisk.normal => t.ios_perm.risk_normal,
      IosPrivacyRisk.unknown => t.ios_perm.risk_unknown,
    };

Color _riskColor(ThemeData theme, IosPrivacyRisk risk) => switch (risk) {
      IosPrivacyRisk.high => theme.colorScheme.error,
      IosPrivacyRisk.sensitive => theme.colorScheme.tertiary,
      IosPrivacyRisk.normal => theme.colorScheme.primary,
      IosPrivacyRisk.unknown => theme.colorScheme.outline,
    };

String _categoryLabel(Translations t, String id) => switch (id) {
      'camera' => t.ios_perm.cat_camera,
      'microphone' => t.ios_perm.cat_microphone,
      'photos' => t.ios_perm.cat_photos,
      'contacts' => t.ios_perm.cat_contacts,
      'location' => t.ios_perm.cat_location,
      'calendar' => t.ios_perm.cat_calendar,
      'reminders' => t.ios_perm.cat_reminders,
      'health' => t.ios_perm.cat_health,
      'motion' => t.ios_perm.cat_motion,
      'bluetooth' => t.ios_perm.cat_bluetooth,
      'tracking' => t.ios_perm.cat_tracking,
      'speech' => t.ios_perm.cat_speech,
      'face_id' => t.ios_perm.cat_face_id,
      'local_network' => t.ios_perm.cat_local_network,
      'media_library' => t.ios_perm.cat_media_library,
      'homekit' => t.ios_perm.cat_homekit,
      'siri' => t.ios_perm.cat_siri,
      'focus' => t.ios_perm.cat_focus,
      _ => t.ios_perm.cat_unknown,
    };
