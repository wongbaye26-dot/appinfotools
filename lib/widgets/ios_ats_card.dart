import 'package:material_ui/material_ui.dart';
import 'package:ipa_parser/ipa_parser.dart' show IosAtsException, IpaInfoPlist;

import '../gen/strings.g.dart';
import 'copy_icon_button.dart';

/// iOS 传输安全（App Transport Security）摘要。
///
/// 只展示 Info.plist 里声明了什么：全局是否放开明文、有哪些按域名的例外。
/// 它不判断「实际网络请求是否走了 HTTPS」——那需要运行时观测，不在静态分析
/// 的能力范围内。因此卡片用「声明」措辞，而不是「存在漏洞」。
class IosAtsCard extends StatelessWidget {
  const IosAtsCard({required this.infoPlist, super.key});

  final IpaInfoPlist? infoPlist;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final arbitrary = infoPlist?.allowsArbitraryLoads;
    final exceptions =
        infoPlist?.atsExceptions.value ?? const <IosAtsException>[];
    final declared = arbitrary != null && arbitrary.hasValue;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.lock_outline,
                    size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child:
                      Text(t.ios_ats.title, style: theme.textTheme.titleSmall),
                ),
                _Chip(
                  label: !declared
                      ? t.ios_ats.arbitrary_unknown
                      : (arbitrary.value == true
                          ? t.ios_ats.arbitrary_on
                          : t.ios_ats.arbitrary_off),
                  tone: !declared
                      ? _Tone.neutral
                      : (arbitrary.value == true ? _Tone.danger : _Tone.ok),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              t.ios_ats.arbitrary_desc,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Text(t.ios_ats.exceptions(count: '${exceptions.length}'),
                style: theme.textTheme.labelLarge),
            const SizedBox(height: 6),
            if (exceptions.isEmpty)
              Text(
                t.ios_ats.no_exceptions,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              )
            else
              for (final exception in exceptions)
                _ExceptionRow(exception: exception),
            const SizedBox(height: 8),
            Text(
              t.ios_ats.hint,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExceptionRow extends StatelessWidget {
  const _ExceptionRow({required this.exception});

  final IosAtsException exception;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final weak = exception.weakensTransport;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (weak) ...[
                Icon(Icons.warning_amber_rounded,
                    size: 15, color: theme.colorScheme.error),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  exception.domain,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              CopyIconButton(text: exception.domain, iconSize: 13),
              if (exception.includesSubdomains == true)
                _Chip(label: t.ios_ats.subdomains, tone: _Tone.neutral),
            ],
          ),
          if (exception.allowsInsecureHttpLoads == true)
            _detail(context, t.ios_ats.insecure_http),
          if (exception.minimumTlsVersion != null)
            _detail(
              context,
              t.ios_ats.min_tls(version: exception.minimumTlsVersion!),
            ),
          if (exception.requiresForwardSecrecy == false)
            _detail(context, t.ios_ats.no_forward_secrecy),
        ],
      ),
    );
  }

  Widget _detail(BuildContext context, String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        '· $text',
        style: theme.textTheme.bodySmall
            ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      ),
    );
  }
}

enum _Tone { danger, ok, neutral }

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.tone});

  final String label;
  final _Tone tone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (Color fg, Color bg) = switch (tone) {
      _Tone.danger => (scheme.error, scheme.error.withValues(alpha: 0.10)),
      _Tone.ok => (scheme.primary, scheme.primary.withValues(alpha: 0.10)),
      _Tone.neutral => (
          scheme.onSurfaceVariant,
          scheme.surfaceContainerHighest
        ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: Theme.of(context)
            .textTheme
            .labelSmall
            ?.copyWith(color: fg, fontWeight: FontWeight.w600),
      ),
    );
  }
}
