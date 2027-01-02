import 'package:analysis_model/analysis_model.dart' show SignatureStatus;
import 'package:material_ui/material_ui.dart';
import 'package:ipa_parser/ipa_parser.dart'
    show
        IosDistributionType,
        IosEntitlement,
        IosProvisioningProfile,
        IosSignatureMaterials,
        X509CertificateInfo,
        X509Parser;

import '../utils/ios_codesign_analyzer.dart' show IosCodeSignResult;

import '../gen/strings.g.dart';
import 'copy_icon_button.dart';

/// iOS 签名与授权面板。
///
/// 三件事必须分开呈现，否则读者会把「文件里写了」当成「系统认可」：
/// * **材料**：`_CodeSignature/`、`embedded.mobileprovision`、证书链；
/// * **声明**：描述文件里的团队、App ID、有效期、设备数、授权项；
/// * **结论**：`codesign` 的验证结果（没装工具时是「未验证」，不是「无效」）。
///
/// 描述文件字段缺失时显示 `-`，不推断；过期判断用同一时刻，避免一次渲染里
/// 跨过有效期边界导致自相矛盾。
class IosSignaturePanel extends StatelessWidget {
  const IosSignaturePanel({
    required this.materials,
    required this.codeSign,
    super.key,
  });

  final IosSignatureMaterials? materials;
  final IosCodeSignResult? codeSign;

  @override
  Widget build(BuildContext context) {
    final materials = this.materials;
    final codeSign = this.codeSign;
    if (materials == null) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.verified_user_outlined),
          title: Text(context.t.ios_signature.title),
          subtitle: Text(context.t.ios_signature.no_materials),
        ),
      );
    }
    final t = context.t;
    final theme = Theme.of(context);
    final now = DateTime.now();
    final profile = materials.profile.hasValue ? materials.profile.value : null;
    final certificates = materials.certificateChain?.certificates ?? const [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.verified_user_outlined,
                      size: 18,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        t.ios_signature.title,
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    _StatusChip(
                      status: codeSign?.status ?? materials.verificationStatus,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _row(
                  theme,
                  t.ios_signature.code_signature,
                  materials.hasCodeSignatureDirectory
                      ? '${t.ios_signature.present}'
                          ' · ${materials.codeSignatureEntries.length}'
                      : t.ios_signature.absent,
                ),
                _row(
                  theme,
                  t.ios_signature.embedded_provision,
                  materials.hasEmbeddedProvision
                      ? t.ios_signature.present
                      : t.ios_signature.absent,
                ),
                _row(
                  theme,
                  t.ios_signature.bundle_path,
                  materials.bundle.path,
                  monospace: true,
                ),
                if (profile != null)
                  _row(
                    theme,
                    t.ios_signature.distribution,
                    _distributionLabel(profile, now, t),
                  ),
                _row(
                  theme,
                  t.ios_signature.certificates,
                  '${certificates.length}',
                ),
                // 结论行：没跑工具就写「未验证」，不能写「无效」。
                if (codeSign != null)
                  _row(
                    theme,
                    t.ios_signature.verification,
                    _verificationLabel(codeSign, t),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      t.ios_signature.not_verified_hint,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                // 没有验证通过时：先说这意味着什么，再给工具原始输出。
                // 判据是「不是 verified」而不是「没有明确结论」—— 验证失败时
                // 用户最需要的恰恰是具体原因，而那几行只出现在 codesign 的
                // 输出里；验证通过时刻意不展示（输出里带着解包临时目录路径）。
                if (codeSign != null &&
                    codeSign.status != SignatureStatus.verified) ...[
                  if (codeSign.status ==
                      SignatureStatus.verificationFailed) ...[
                    const SizedBox(height: 8),
                    Text(
                      switch (codeSign.mainBinaryDecrypted) {
                        true => t.signature.failed_decrypted_hint,
                        false => t.signature.failed_code_modified_hint,
                        null => codeSign.rawOutput.contains(
                                'code or signature have been modified')
                            ? t.signature.failed_code_modified_hint
                            : t.signature.failed_generic_hint,
                      },
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                  if (codeSign.rawOutput.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      t.signature.diagnostics,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    SelectableText(
                      codeSign.rawOutput,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
        if (profile != null && profile.hasAnyValue)
          _ProfileCard(profile: profile, now: now, t: t),
        if (profile != null && profile.entitlements.isNotEmpty)
          _EntitlementsCard(entitlements: profile.entitlements, t: t),
        for (final certificate in certificates)
          _CertificateCard(certificate: certificate, t: t),
      ],
    );
  }

  static String _distributionLabel(
    IosProvisioningProfile profile,
    DateTime now,
    Translations t,
  ) {
    final label = switch (profile.distribution) {
      IosDistributionType.development =>
        t.ios_signature.distribution_development,
      IosDistributionType.adHoc => t.ios_signature.distribution_adhoc,
      IosDistributionType.enterprise => t.ios_signature.distribution_enterprise,
      IosDistributionType.appStore => t.ios_signature.distribution_app_store,
      IosDistributionType.unknown => t.ios_signature.unknown_value,
    };
    return profile.isExpiredAt(now) == true
        ? '$label · ${t.ios_signature.expired}'
        : label;
  }

  static String _verificationLabel(IosCodeSignResult result, Translations t) {
    if (!result.toolExecuted) {
      return t.signature.status_tool_unavailable;
    }
    return switch (result.status) {
      SignatureStatus.verified => t.signature.status_verified,
      SignatureStatus.verificationFailed => t.signature.status_failed,
      SignatureStatus.toolUnavailable => t.signature.status_tool_unavailable,
      SignatureStatus.unknown => t.signature.status_unknown,
    };
  }

  static Widget _row(
    ThemeData theme,
    String label,
    String value, {
    bool monospace = false,
  }) =>
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 132,
              child: Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            Expanded(
              child: SelectableText(
                value,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: monospace ? 'monospace' : null,
                ),
              ),
            ),
          ],
        ),
      );
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});

  final SignatureStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (label, color) = switch (status) {
      SignatureStatus.verified => (
          context.t.signature.status_verified,
          theme.colorScheme.primary,
        ),
      SignatureStatus.verificationFailed => (
          context.t.signature.status_failed,
          theme.colorScheme.error,
        ),
      SignatureStatus.toolUnavailable => (
          context.t.signature.status_tool_unavailable,
          theme.colorScheme.tertiary,
        ),
      SignatureStatus.unknown => (
          context.t.signature.status_unknown,
          theme.colorScheme.onSurfaceVariant,
        ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(color: color),
      ),
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.profile,
    required this.now,
    required this.t,
  });

  final IosProvisioningProfile profile;
  final DateTime now;
  final Translations t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final expired = profile.isExpiredAt(now);
    String text<T>(dynamic field) =>
        field.value == null ? '-' : field.value.toString();
    String date(dynamic field) =>
        (field.value as DateTime?)?.toIso8601String().split('.').first ?? '-';

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.description_outlined, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    t.ios_signature.profile_title,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                if (expired == true)
                  Text(
                    t.ios_signature.expired,
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: theme.colorScheme.error),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            IosSignaturePanel._row(
                theme, t.ios_signature.profile_name, text(profile.name)),
            IosSignaturePanel._row(
                theme, t.ios_signature.app_id_name, text(profile.appIdName)),
            IosSignaturePanel._row(
              theme,
              t.ios_signature.team_id,
              profile.teamIdentifiers.value?.join(', ') ?? '-',
              monospace: true,
            ),
            IosSignaturePanel._row(
              theme,
              t.ios_signature.app_identifier,
              text(profile.applicationIdentifier),
              monospace: true,
            ),
            IosSignaturePanel._row(
              theme,
              t.ios_signature.uuid,
              text(profile.uuid),
              monospace: true,
            ),
            IosSignaturePanel._row(
                theme, t.ios_signature.created, date(profile.creationDate)),
            IosSignaturePanel._row(
                theme, t.ios_signature.expires, date(profile.expirationDate)),
            IosSignaturePanel._row(
              theme,
              t.ios_signature.device_count,
              profile.provisionedDeviceCount.value?.toString() ??
                  (profile.provisionsAllDevices.value == true
                      ? t.ios_signature.all_devices
                      : '-'),
            ),
            IosSignaturePanel._row(
              theme,
              t.ios_signature.get_task_allow,
              profile.getTaskAllow.value == null
                  ? '-'
                  : (profile.getTaskAllow.value!
                      ? t.ios_signature.enabled
                      : t.ios_signature.disabled),
            ),
          ],
        ),
      ),
    );
  }
}

class _EntitlementsCard extends StatelessWidget {
  const _EntitlementsCard({required this.entitlements, required this.t});

  final List<IosEntitlement> entitlements;
  final Translations t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sorted = [...entitlements]..sort((a, b) => a.key.compareTo(b.key));
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.key_outlined, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${t.ios_signature.entitlements} '
                    '(${entitlements.length})',
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              t.ios_signature.entitlements_hint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            for (final entitlement in sorted)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_isNotable(entitlement))
                      Padding(
                        padding: const EdgeInsets.only(right: 6, top: 1),
                        child: Icon(
                          Icons.priority_high,
                          size: 14,
                          color: theme.colorScheme.error,
                        ),
                      ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SelectableText(
                            entitlement.key,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            entitlement.valueText,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// 只标「值得看一眼」的授权项，不宣称它们一定有问题：
  /// `get-task-allow`（可调试）、`aps-environment`（推送环境）、
  /// `com.apple.developer.*`（需要专门能力授权）。
  static bool _isNotable(IosEntitlement entitlement) {
    if (entitlement.key == 'get-task-allow') return true;
    if (entitlement.key == 'aps-environment') return true;
    return entitlement.key.startsWith('com.apple.developer.');
  }
}

class _CertificateCard extends StatelessWidget {
  const _CertificateCard({required this.certificate, required this.t});

  final X509CertificateInfo certificate;
  final Translations t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t.ios_signature.certificate_title,
                style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            IosSignaturePanel._row(
                theme, t.signature.subject, certificate.subject ?? '-'),
            IosSignaturePanel._row(
                theme, t.signature.issuer, certificate.issuer ?? '-'),
            IosSignaturePanel._row(theme, t.signature.serial_number,
                certificate.serialNumberHex ?? '-',
                monospace: true),
            IosSignaturePanel._row(
              theme,
              t.signature.valid_until,
              certificate.notAfter?.toIso8601String().split('.').first ?? '-',
            ),
            IosSignaturePanel._row(
              theme,
              t.signature.key_algorithm,
              '${certificate.publicKeyAlgorithm}'
              '${certificate.publicKeyBits != null ? ' (${certificate.publicKeyBits} bits)' : ''}',
            ),
            Row(
              children: [
                Expanded(
                  child: SelectableText(
                    X509Parser.formatFingerprint(
                      certificate.sha256Fingerprint ?? '',
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
                CopyIconButton(
                  text: X509Parser.formatFingerprint(
                    certificate.sha256Fingerprint ?? '',
                  ),
                  iconSize: 16,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
