import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:analysis_model/analysis_model.dart'
    show Component, SbomVulnerability;
import 'package:apk_info_tool/models/analysis/package_analysis_result.dart';
import 'package:apk_info_tool/utils/analysis_report.dart';
import 'package:apk_info_tool/utils/report_exporter.dart';
import 'package:apk_info_tool/utils/report_extras.dart';
import 'package:apk_info_tool/utils/component_catalog.dart';
import 'package:apk_info_tool/utils/disposition_store.dart';
import 'package:apk_info_tool/utils/finding_identity.dart';
import 'package:apk_info_tool/utils/sbom_builder.dart';
import 'package:apk_info_tool/utils/spdx_builder.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;

/// 导出格式。
enum ExportFormat { markdown, json, html, sbom, spdx }

/// 导出范围。
enum ExportScope { full, securityOnly }

/// 现代化导出报告对话框。
///
/// 提供格式选择、范围选择和导出进度指示。
class ExportReportDialog extends StatefulWidget {
  final PackageAnalysisResult analysis;

  /// 安装包路径。给了才能把「库识别」写进报告（需要重新读 DEX / 原生库）；
  /// 为 `null` 时报告退回不含库识别的旧结构，不会假装「没有 SDK」。
  final String? archivePath;

  /// 调用方已经算好的组件（iOS 的 framework / appex）。
  ///
  /// iOS 组件身份来自解析阶段的 `Info.plist`，导出时不应再回读归档；
  /// 没有就传空列表，SBOM 只含 Android 库识别结果。
  final List<Component> extraComponents;

  /// 打开时预先选中的格式。SBOM 面板的「导出 CycloneDX / SPDX」直接落到
  /// 对应格式，不用再让人在对话框里翻一次。
  final ExportFormat initialFormat;

  /// 本次会话里已经生成的 AI 研判附录（Markdown）。
  ///
  /// 只在 Markdown / HTML 导出时追加；JSON 不放——AI 结果有自己的
  /// `ai-report-1` 契约，混进静态报告会让消费方以为 v16 多了必填字段。
  final String? aiAppendix;

  /// 同一份 AI 研判的 HTML 片段（不含 `<html>`/`<style>`）。
  final String? aiHtmlSection;

  const ExportReportDialog({
    super.key,
    required this.analysis,
    this.archivePath,
    this.extraComponents = const [],
    this.initialFormat = ExportFormat.markdown,
    this.aiAppendix,
    this.aiHtmlSection,
  });

  @override
  State<ExportReportDialog> createState() => _ExportReportDialogState();
}

class _ExportReportDialogState extends State<ExportReportDialog> {
  late ExportFormat _format = widget.initialFormat;
  ExportScope _scope = ExportScope.full;
  bool _exporting = false;
  late bool _includeAi =
      widget.aiAppendix != null || widget.aiHtmlSection != null;

  bool get _hasAi => widget.aiAppendix != null || widget.aiHtmlSection != null;

  String get _fileExtension => switch (_format) {
        ExportFormat.markdown => 'md',
        ExportFormat.json => 'json',
        ExportFormat.html => 'html',
        // CycloneDX / SPDX 都是 JSON，扩展名用 json，文件名带格式后缀区分。
        ExportFormat.sbom || ExportFormat.spdx => 'json',
      };

  String get _suggestedFileName {
    final base = widget.analysis.fileName.value ?? 'package';
    final stem = path.basenameWithoutExtension(base);
    final suffix = switch (_format) {
      ExportFormat.spdx => '${widget.analysis.platform.name}_spdx',
      // SBOM 只描述组件，范围选择对它没有意义；文件名单独标出。
      ExportFormat.sbom when _scope == ExportScope.full =>
        '${widget.analysis.platform.name}_sbom',
      ExportFormat.sbom => '${widget.analysis.platform.name}_sbom',
      _ => switch (_scope) {
          ExportScope.full => '${widget.analysis.platform.name}_report',
          ExportScope.securityOnly =>
            '${widget.analysis.platform.name}_security',
        },
    };
    return '${stem}_$suffix.$_fileExtension';
  }

  Future<Map<String, String>> _collectDispositions() async {
    final security = widget.analysis.security;
    if (security == null || security.findings.isEmpty) return const {};
    final store = DispositionStore.instance;
    await store.ensureLoaded();
    final result = <String, String>{};
    for (final finding in security.findings) {
      final fingerprint = FindingIdentity.of(finding);
      final record = store.records[fingerprint];
      if (record != null) result[fingerprint] = record.disposition.jsonValue;
    }
    return result;
  }

  Future<void> _doExport() async {
    setState(() => _exporting = true);

    final now = DateTime.now();
    // 范围选择必须真的生效：早先 `_scope` 只影响了建议文件名，
    // 用户选「仅安全检测」仍然会导出一整份报告。
    final securityOnly = _scope == ExportScope.securityOnly;

    // 误报处置只导出「当前发现里真实出现」的指纹，历史遗留不写。
    final dispositions = await _collectDispositions();

    // 权限分级与库识别是异步的，而报告渲染是纯函数 —— 先采集再渲染。
    // 采集失败只让这两块缺席，不影响报告本体。
    ReportExtras? extras;
    try {
      extras = await ReportExtras.collect(
        result: widget.analysis,
        archivePath: widget.archivePath,
        dispositions: dispositions,
      );
    } catch (error) {
      debugPrint('ExportReportDialog: 采集报告补充数据失败: $error');
    }

    // SBOM 与 SPDX 共用同一份组件身份：优先用采集到的组件（规则命中 +
    // 包内清单，含许可证声明），没采集到时退回库识别结果。
    final components = [
      ...?extras?.components ??
          (extras?.libraries == null
              ? null
              : ComponentCatalog.fromLibraryReport(
                  extras!.libraries,
                  artifactPath: widget.archivePath,
                )),
      ...widget.extraComponents,
    ];

    final content = switch (_format) {
      ExportFormat.markdown => AnalysisReport.render(
          widget.analysis,
          t,
          generatedAt: now,
          securityOnly: securityOnly,
          extras: extras,
          aiAppendix: _includeAi ? widget.aiAppendix : null,
        ),
      ExportFormat.json => AnalysisReport.renderJson(
          widget.analysis,
          generatedAt: now,
          t: t,
          securityOnly: securityOnly,
          extras: extras,
        ),
      ExportFormat.sbom => SbomBuilder.toJsonString(
          SbomBuilder.buildCycloneDx(
            appName: widget.analysis.appName.value ??
                (widget.analysis.fileName.value ?? 'package'),
            appVersion: widget.analysis.version.value,
            packageName: widget.analysis.packageId.value,
            packageSha256: widget.analysis.sha256.value,
            components: SbomBuilder.fromComponents(components),
            // 漏洞只在真的跑过匹配时才有；空列表就不写 CycloneDX 的
            // `vulnerabilities` 键，避免被读成「已检查且无漏洞」。
            vulnerabilities: [
              for (final hit in extras?.vulnerabilities?.hits ?? const [])
                if (hit.match.purl.isNotEmpty)
                  SbomVulnerability(
                    id: hit.match.vulnerability.id,
                    purl: hit.match.purl,
                    version: hit.match.version,
                    summary: hit.match.vulnerability.summary,
                    severity: hit.severity,
                    cvssVector: hit.match.vulnerability.cvssVector,
                    cvssScore: hit.match.vulnerability.cvssScore,
                    aliases: hit.match.vulnerability.aliases,
                  ),
            ],
            timestamp: now,
          ),
        ),
      ExportFormat.spdx => SpdxBuilder.toJsonString(
          SpdxBuilder.build(
            appName: widget.analysis.appName.value ??
                (widget.analysis.fileName.value ?? 'package'),
            appVersion: widget.analysis.version.value,
            packageName: widget.analysis.packageId.value,
            packageSha256: widget.analysis.sha256.value,
            components: components,
            timestamp: now,
          ),
        ),
      ExportFormat.html => AnalysisReport.renderHtml(
          widget.analysis,
          t,
          generatedAt: now,
          securityOnly: securityOnly,
          extras: extras,
          aiSectionHtml: _includeAi ? widget.aiHtmlSection : null,
        ),
    };

    // 弹面板 + 写盘走共用实现：取消 / 成功 / 失败三态都由它分好，
    // 不会再出现「用户取消却报导出失败」。
    final outcome = await ReportExporter.save(
      t: t,
      dialogTitle: t.report.export_action,
      suggestedFileName: _suggestedFileName,
      content: content,
      allowedExtensions: [_fileExtension],
    );

    if (!mounted) return;
    if (outcome.isCancelled) {
      Navigator.of(context).pop();
    } else if (outcome.isSaved) {
      Navigator.of(context).pop(true);
    } else {
      Navigator.of(context).pop(outcome.failure);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final hasSecurity = widget.analysis.security != null;

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.description_outlined, color: colorScheme.primary),
          const SizedBox(width: 12),
          Text(t.report.export_action),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: _exporting
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(
                    t.report.exporting,
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 格式选择
                  Text(
                    t.report.format,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<ExportFormat>(
                    segments: const [
                      ButtonSegment(
                        value: ExportFormat.markdown,
                        label: Text('Markdown'),
                        icon: Icon(Icons.description),
                      ),
                      ButtonSegment(
                        value: ExportFormat.json,
                        label: Text('JSON'),
                        icon: Icon(Icons.code),
                      ),
                      ButtonSegment(
                        value: ExportFormat.html,
                        label: Text('HTML'),
                        icon: Icon(Icons.language),
                      ),
                      ButtonSegment(
                        value: ExportFormat.sbom,
                        label: Text('SBOM'),
                        icon: Icon(Icons.inventory_2_outlined),
                      ),
                      ButtonSegment(
                        value: ExportFormat.spdx,
                        label: Text('SPDX'),
                        icon: Icon(Icons.account_tree_outlined),
                      ),
                    ],
                    selected: {_format},
                    onSelectionChanged: (set) {
                      if (set.isNotEmpty) {
                        setState(() => _format = set.first);
                      }
                    },
                  ),
                  const SizedBox(height: 24),
                  // 范围选择
                  Text(
                    t.report.scope,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<ExportScope>(
                    segments: [
                      ButtonSegment(
                        value: ExportScope.full,
                        label: Text(t.report.full_report),
                        icon: const Icon(Icons.article),
                      ),
                      ButtonSegment(
                        value: ExportScope.securityOnly,
                        label: Text(t.report.security_only),
                        icon: const Icon(Icons.security),
                        enabled: hasSecurity,
                      ),
                    ],
                    selected: {_scope},
                    onSelectionChanged: (set) {
                      if (set.isNotEmpty) {
                        setState(() => _scope = set.first);
                      }
                    },
                  ),
                  if (!hasSecurity) ...[
                    const SizedBox(height: 8),
                    Text(
                      t.report.security_not_performed,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.hintColor,
                      ),
                    ),
                  ],
                  if (_hasAi &&
                      (_format == ExportFormat.markdown ||
                          _format == ExportFormat.html)) ...[
                    const SizedBox(height: 16),
                    CheckboxListTile(
                      value: _includeAi,
                      onChanged: (value) =>
                          setState(() => _includeAi = value ?? false),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(t.report.include_ai),
                      subtitle: Text(t.report.include_ai_hint),
                    ),
                  ],
                  const SizedBox(height: 24),
                  // 文件名预览
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: colorScheme.outlineVariant),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t.report.file_name,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.hintColor,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _suggestedFileName,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontFamily: 'monospace',
                            fontFamilyFallback: const ['Menlo', 'Courier'],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
      actions: _exporting
          ? null
          : [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(t.base.cancel),
              ),
              FilledButton.icon(
                onPressed: _doExport,
                icon: const Icon(Icons.download, size: 18),
                label: Text(t.report.export_action),
              ),
            ],
    );
  }
}
