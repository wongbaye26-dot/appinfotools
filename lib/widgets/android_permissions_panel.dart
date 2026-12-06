import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/utils/android_metadata.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// 权限清单面板（「权限」Tab）。
///
/// 版式对齐 ApkInfoPlus：**说明与分析结果分列**，不把官方文案揉进风险分组里。
/// 上面是工具条（过滤、数量、风险筛选、复制全部），下面是一张表：
/// 权限（含保护级别）/ 说明（官方标题 + 正文）/ 风险（本工具的策略分级）。
///
/// 风险分级是**本工具的策略**，不是 Android 的官方分类 —— 平台只分
/// dangerous/normal/signature，而 dangerous 里既有通讯录也有通知，全标红会让
/// 提示失去意义。表格底部的说明就是为了避免用户把「高风险」读成
/// 「这个应用有问题」。
class AndroidPermissionsPanel extends StatefulWidget {
  const AndroidPermissionsPanel({super.key, required this.permissions});

  final List<String> permissions;

  @override
  State<AndroidPermissionsPanel> createState() =>
      _AndroidPermissionsPanelState();
}

class _AndroidPermissionsPanelState extends State<AndroidPermissionsPanel> {
  final _controller = TextEditingController();
  AndroidPermissionRisk? _riskFilter;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = TranslationProvider.of(context).translations;
    final theme = Theme.of(context);
    final meta = AndroidMetadata.instance;

    final entries = [
      for (final name in widget.permissions) _PermissionEntry.of(name, meta),
    ]..sort((a, b) {
        final byRisk = a.risk.index.compareTo(b.risk.index);
        return byRisk != 0 ? byRisk : a.shortName.compareTo(b.shortName);
      });

    if (entries.isEmpty) {
      return Card(
        child: ListTile(
          title: Text(t.apk_info.permissions),
          subtitle: Text('-'),
        ),
      );
    }

    final counts = {
      for (final risk in AndroidPermissionRisk.values)
        risk: entries.where((e) => e.risk == risk).length,
    };

    final query = _controller.text.trim().toLowerCase();
    final visible = entries.where((entry) {
      if (_riskFilter != null && entry.risk != _riskFilter) return false;
      if (query.isEmpty) return true;
      return entry.name.toLowerCase().contains(query) ||
          (entry.label ?? '').toLowerCase().contains(query);
    }).toList();

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _Toolbar(
            controller: _controller,
            total: entries.length,
            counts: counts,
            selected: _riskFilter,
            onQueryChanged: (_) => setState(() {}),
            onSelectRisk: (risk) => setState(() => _riskFilter = risk),
            onCopyAll: () async {
              await Clipboard.setData(
                  ClipboardData(text: widget.permissions.join('\n')));
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(t.apk_info.permission_copied)),
              );
            },
            t: t,
          ),
          const Divider(height: 1),
          _HeaderRow(t: t),
          if (visible.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
              child: Text(
                t.apk_info.permission_no_match,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            )
          else
            for (final entry in visible) ...[
              const Divider(height: 1),
              _PermissionRow(entry: entry, t: t),
            ],
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Text(
              t.apk_info.permission_risk_note,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.controller,
    required this.total,
    required this.counts,
    required this.selected,
    required this.onQueryChanged,
    required this.onSelectRisk,
    required this.onCopyAll,
    required this.t,
  });

  final TextEditingController controller;
  final int total;
  final Map<AndroidPermissionRisk, int> counts;
  final AndroidPermissionRisk? selected;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<AndroidPermissionRisk?> onSelectRisk;
  final Future<void> Function() onCopyAll;
  final Translations t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final search = SizedBox(
                width: constraints.maxWidth >= 620 ? 260 : null,
                child: TextField(
                  controller: controller,
                  onChanged: onQueryChanged,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: t.apk_info.permission_filter_hint,
                    prefixIcon: const Icon(Icons.search, size: 18),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              );
              final trailing = Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    t.apk_info.permission_count(count: total),
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(width: 8),
                  TextButton.icon(
                    onPressed: onCopyAll,
                    icon: const Icon(Icons.copy_all_outlined, size: 16),
                    label: Text(t.apk_info.permission_copy_all),
                  ),
                ],
              );
              if (constraints.maxWidth < 620) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [search, const SizedBox(height: 8), trailing],
                );
              }
              return Row(children: [search, const Spacer(), trailing]);
            },
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _FilterChip(
                label: t.apk_info.permission_filter_all,
                count: total,
                selected: selected == null,
                color: theme.colorScheme.primary,
                onTap: () => onSelectRisk(null),
              ),
              for (final risk in AndroidPermissionRisk.values)
                if (counts[risk]! > 0)
                  _FilterChip(
                    label: _riskLabel(t, risk),
                    count: counts[risk]!,
                    selected: selected == risk,
                    color: _riskColor(theme, risk),
                    onTap: () => onSelectRisk(risk),
                  ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.16) : Colors.transparent,
          border: Border.all(
            color: selected ? color : theme.colorScheme.outlineVariant,
          ),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          '$label $count',
          style: theme.textTheme.labelSmall?.copyWith(
            color: selected ? color : theme.colorScheme.onSurfaceVariant,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({required this.t});

  final Translations t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      letterSpacing: 0.6,
    );
    return Container(
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        children: [
          Expanded(
              flex: 4,
              child:
                  Text(t.apk_info.permission_column_permission, style: style)),
          Expanded(
              flex: 7,
              child:
                  Text(t.apk_info.permission_column_description, style: style)),
          SizedBox(
            width: 172,
            child: Text(t.apk_info.permission_column_risk, style: style),
          ),
        ],
      ),
    );
  }
}

class _PermissionRow extends StatelessWidget {
  const _PermissionRow({required this.entry, required this.t});

  final _PermissionEntry entry;
  final Translations t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          entry.shortName,
          style: theme.textTheme.bodySmall?.copyWith(
            fontFamily: 'monospace',
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        if (entry.protection != null)
          _ProtectionChip(protection: entry.protection!, t: t)
        else
          Text(
            t.apk_info.permission_custom,
            style: theme.textTheme.labelSmall?.copyWith(
              fontStyle: FontStyle.italic,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );

    final middle = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          entry.label ?? entry.shortName,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          entry.description ?? t.apk_info.permission_no_description,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );

    final right = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _RiskChip(risk: entry.risk, label: _riskLabel(t, entry.risk)),
        const SizedBox(width: 4),
        IconButton(
          tooltip: t.apk_info.permission_copy_one,
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.copy_outlined, size: 16),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: entry.name));
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(t.apk_info.permission_copied)),
            );
          },
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 640;
        if (!wide) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: left),
                    right,
                  ],
                ),
                const SizedBox(height: 8),
                middle,
              ],
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: left),
              Expanded(flex: 6, child: middle),
              Expanded(
                flex: 3,
                child: Align(
                  alignment: Alignment.topRight,
                  child: right,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PermissionEntry {
  _PermissionEntry({
    required this.name,
    required this.shortName,
    required this.label,
    required this.description,
    required this.protection,
    required this.risk,
  });

  final String name;
  final String shortName;
  final String? label;
  final String? description;
  final AndroidProtection? protection;
  final AndroidPermissionRisk risk;

  factory _PermissionEntry.of(String name, AndroidMetadata meta) {
    const prefix = 'android.permission.';
    final shortName =
        name.startsWith(prefix) ? name.substring(prefix.length) : name;
    return _PermissionEntry(
      name: name,
      shortName: shortName,
      label: meta.permissionLabel(name),
      description: meta.permissionDescription(name),
      protection: meta.protectionOf(name),
      risk: meta.riskOf(name),
    );
  }
}

String _riskLabel(Translations t, AndroidPermissionRisk risk) {
  return switch (risk) {
    AndroidPermissionRisk.high => t.apk_info.permission_risk_high,
    AndroidPermissionRisk.sensitive => t.apk_info.permission_risk_sensitive,
    AndroidPermissionRisk.normal => t.apk_info.permission_risk_normal,
    AndroidPermissionRisk.system => t.apk_info.permission_risk_system,
    AndroidPermissionRisk.unknown => t.apk_info.permission_risk_unknown,
  };
}

/// 保护级别徽标：正文只写基本级别（dangerous/signature/normal…），附加标志
/// （runtime、privileged…）放进 tooltip —— 它们对「普通应用能不能拿到这条
/// 权限」的结论有影响，但一行 chip 塞不下。
class _ProtectionChip extends StatelessWidget {
  const _ProtectionChip({required this.protection, required this.t});

  final AndroidProtection protection;
  final Translations t;

  @override
  Widget build(BuildContext context) {
    final level = switch (protection.base) {
      AndroidProtectionBase.dangerous => t.apk_info.permission_base_dangerous,
      AndroidProtectionBase.signature => t.apk_info.permission_base_signature,
      AndroidProtectionBase.signatureOrSystem =>
        t.apk_info.permission_base_signature_or_system,
      AndroidProtectionBase.internal => t.apk_info.permission_base_internal,
      AndroidProtectionBase.normal => t.apk_info.permission_base_normal,
    };
    final details = [
      '0x${protection.raw.toRadixString(16)}',
      ...protection.flags.map((flag) => _flagLabel(flag, t)),
    ].join(', ');
    return Tooltip(
      message: t.apk_info.permission_protection(level: '$level ($details)'),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          border:
              Border.all(color: Theme.of(context).colorScheme.outlineVariant),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          level,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontFamily: 'monospace',
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      ),
    );
  }
}

String _flagLabel(String flag, Translations t) => switch (flag) {
      'privileged' => t.apk_info.protection_flag_privileged,
      'development' => t.apk_info.protection_flag_development,
      'appop' => t.apk_info.protection_flag_appop,
      'pre23' => t.apk_info.protection_flag_pre23,
      'installer' => t.apk_info.protection_flag_installer,
      'verifier' => t.apk_info.protection_flag_verifier,
      'preinstalled' => t.apk_info.protection_flag_preinstalled,
      'setup' => t.apk_info.protection_flag_setup,
      'instant' => t.apk_info.protection_flag_instant,
      'runtime' => t.apk_info.protection_flag_runtime,
      'oem' => t.apk_info.protection_flag_oem,
      'vendorPrivileged' => t.apk_info.protection_flag_vendor_privileged,
      'textClassifier' => t.apk_info.protection_flag_text_classifier,
      'wellbeing' => t.apk_info.protection_flag_wellbeing,
      'documenter' => t.apk_info.protection_flag_documenter,
      'configurator' => t.apk_info.protection_flag_configurator,
      'incidentReportApprover' =>
        t.apk_info.protection_flag_incident_report_approver,
      'appPredictor' => t.apk_info.protection_flag_app_predictor,
      'module' => t.apk_info.protection_flag_module,
      'companion' => t.apk_info.protection_flag_companion,
      'retailDemo' => t.apk_info.protection_flag_retail_demo,
      'recents' => t.apk_info.protection_flag_recents,
      'role' => t.apk_info.protection_flag_role,
      'knownSigner' => t.apk_info.protection_flag_known_signer,
      _ => flag,
    };

class _RiskChip extends StatelessWidget {
  const _RiskChip({required this.risk, required this.label});

  final AndroidPermissionRisk risk;
  final String label;

  @override
  Widget build(BuildContext context) {
    final color = _riskColor(Theme.of(context), risk);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
      ),
    );
  }
}

Color _riskColor(ThemeData theme, AndroidPermissionRisk risk) {
  return switch (risk) {
    AndroidPermissionRisk.high => theme.colorScheme.error,
    AndroidPermissionRisk.sensitive => theme.colorScheme.tertiary,
    AndroidPermissionRisk.normal => theme.colorScheme.primary,
    AndroidPermissionRisk.system => theme.colorScheme.secondary,
    AndroidPermissionRisk.unknown => theme.colorScheme.outline,
  };
}
