import 'dart:convert';

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/utils/analysis_diagnostic_text.dart';
import 'package:apk_info_tool/utils/capability_aggregation.dart';
import 'package:apk_info_tool/models/analysis/hardening.dart';
import 'package:apk_info_tool/models/analysis/analysis_run.dart';
import 'package:apk_info_tool/models/analysis/package_analysis_result.dart';
import 'package:apk_info_tool/utils/android_metadata.dart'
    show AndroidPermissionRisk, AndroidProtectionBase;
import 'package:apk_info_tool/utils/format.dart';
import 'package:apk_info_tool/utils/html_report.dart';
import 'package:apk_info_tool/utils/detail_renderer.dart';
import 'package:apk_info_tool/utils/report_extras.dart';
import 'package:apk_info_tool/utils/vulnerability_scanner.dart';
import 'package:apk_info_tool/utils/field_value_text.dart';
import 'package:apk_info_tool/utils/security_label_text.dart';
import 'package:apk_parser/apk_parser.dart'
    show LibraryGroup, LibraryHit, LibraryReport, NativeLibraryEntry;
import 'package:ipa_parser/ipa_parser.dart'
    show IosAuthorizationVerdict, IosIconConfiguration;
import 'package:path/path.dart' as path;

/// 把统一分析结果渲染成一份可读、可归档的报告。
///
/// 用 Markdown 而不是纯文本：它仍是纯文本（可以直接进邮件、工单、diff），
/// 又能在支持的地方正常显示表格。
///
/// 报告的重点**不是复述界面**，而是把界面上一闪而过、或者用户没注意到的
/// 东西固定下来：
///
/// - 每个字段都带上**状态与来源**。只列值会把「文件里没有」「我们没读出来」
///   「这个来源不报」压成同一个空白，而那正是排查时最需要区分的；
/// - 每个「没做」的检查都单独列出来。报告里出现空白时，读者必须能分辨
///   那是「查了没有」还是「根本没查」；
/// - 工具的原始输出原样附上。结论是「无法确认」时，原因只在那里。
///
/// 渲染是纯函数（[Translations] 与时间都从外面传），因此可以直接单测。
class AnalysisReport {
  AnalysisReport._();

  /// 渲染报告正文。
  ///
  /// [generatedAt] 由调用方给出，不读系统时钟 —— 测试才能固定输出。
  ///
  /// [securityOnly] 为 `true` 时只输出安全章节（供导出对话框的
  /// 「仅安全检测」范围使用）。文件与平台信息仍会保留 —— 没有它们，
  /// 这份安全报告对不上是哪份文件。
  static String render(
    PackageAnalysisResult result,
    Translations t, {
    required DateTime generatedAt,
    bool securityOnly = false,
    ReportExtras? extras,
    String? aiAppendix,
  }) {
    final sb = StringBuffer();

    _header(sb, result, t, generatedAt);
    if (!securityOnly) {
      _basicInfo(sb, result, t);
      _conclusion(sb, result, t);
      switch (result.platform) {
        case PackagePlatform.android:
          _androidSection(sb, result, t, extras);
        case PackagePlatform.ios:
          _iosSection(sb, result, t);
        case PackagePlatform.unknown:
          break;
      }
      // 库识别与权限说明都是「界面有、导出没有」的事实。放在平台段之后：
      // 它们描述的是包里的内容，不是风险结论。
      if (result.platform == PackagePlatform.android) {
        _librariesSection(sb, t, extras?.libraries);
      }
      _sbomSection(sb, t, extras?.components);
      _vulnerabilitySection(sb, t, extras?.vulnerabilities);
      // 敏感信息：任何平台都可能有（iOS 的配置 plist / 打包进去的脚本）。
      _secretsSection(sb, t, extras?.secrets);
      _dispositionsSection(sb, t, extras?.dispositions);
      // 分包一致性单列一节。放在平台段之后、安全段之前：它是**结构事实**，
      // 不是风险结论 —— 混进安全段会被读成「发现了风险」。
      _splitConsistency(sb, result, t);
    }
    _securitySection(sb, result, t);
    // 「网络」是报告八部分里独立的一部分：从发现项的证据里也能看到域名，
    // 但那是「顺带看到」，不是「有一节专门回答包里写了哪些域名」。
    _networkSection(sb, result, t);
    // 覆盖放在「未覆盖范围」之前：先逐维度说清覆盖到哪，再说报告级的未执行项。
    _coverage(sb, result, t);
    _limitations(sb, result, t);
    if (!securityOnly) _diagnostics(sb, result, t);
    // AI 附录放在最后：它依赖模型与 Key，不是每次导出都有。
    // JSON 不放这块——AI 结果有自己的 `ai-report-1` 契约，混进 v16 会让
    // 消费方以为静态报告突然多了必填字段。
    if (aiAppendix != null && aiAppendix.trim().isNotEmpty) {
      sb
        ..writeln()
        ..writeln('## ${t.report.ai_appendix_title}')
        ..writeln()
        ..writeln(t.report.ai_appendix_hint)
        ..writeln()
        ..writeln(aiAppendix.trimRight());
    }

    return '${sb.toString().trimRight()}\n';
  }

  /// 建议的文件名。
  ///
  /// 带上平台与时间戳：用户常常要为同一个包的不同版本各存一份报告，
  /// 同名文件会互相覆盖。
  static String suggestedFileName(
    PackageAnalysisResult result,
    DateTime generatedAt,
  ) {
    final base = result.fileName.value ?? 'package';
    final stem = path.basenameWithoutExtension(base);
    final stamp = generatedAt
        .toUtc()
        .toIso8601String()
        .replaceAll(':', '')
        .replaceAll('-', '')
        .split('.')
        .first;
    return '${stem}_${result.platform.name}_$stamp.md';
  }

  // ---------------------------------------------------------------------------
  // 各段
  // ---------------------------------------------------------------------------

  static void _header(
    StringBuffer sb,
    PackageAnalysisResult result,
    Translations t,
    DateTime generatedAt,
  ) {
    sb
      ..writeln('# ${t.report.title}')
      ..writeln()
      ..writeln('- ${t.report.file}: ${_inline(result.fileName.value)}')
      ..writeln('- ${t.report.platform}: ${_platformLabel(result, t)}')
      ..writeln('- ${t.report.size}: ${result.fileSize.value ?? '-'} '
          '${t.report.bytes}')
      ..writeln('- ${t.report.generated_at}: '
          '${generatedAt.toUtc().toIso8601String()}')
      ..writeln();
  }

  static void _basicInfo(
    StringBuffer sb,
    PackageAnalysisResult result,
    Translations t,
  ) {
    sb
      ..writeln('## ${t.report.basic_info}')
      ..writeln()
      ..writeln('| ${t.report.column_field} | ${t.report.column_value} | '
          '${t.report.column_status} | ${t.report.column_source} | '
          '${t.report.column_note} |')
      ..writeln('| --- | --- | --- | --- | --- |');

    _row(sb, t.apk_info.app_name, result.appName);
    _row(sb, t.report.package_id, result.packageId);
    _row(sb, t.apk_info.version_name, result.version);
    _row(sb, t.apk_info.version_code, result.buildNumber);
    _row(sb, 'SHA-256', result.sha256);

    sb.writeln();
  }

  static void _conclusion(
    StringBuffer sb,
    PackageAnalysisResult result,
    Translations t,
  ) {
    sb
      ..writeln('## ${t.report.conclusion}')
      ..writeln()
      ..writeln('- ${t.apk_info.signature_info}: '
          '${DetailRenderer.signatureVerdictLabel(result.signatureVerdict, t)}');

    // ---- 授权比对：只在「不匹配」时进结论 ----
    //
    // 「描述文件授权的是**另一个**应用」比签名失败更硬 —— 它说明这个包
    // 挂着别人的描述文件，重签/重打包已经是结论而不是线索。这条此前只出现在
    // 「签名与授权」章节中部，读者要翻很久。
    final auth = result.ios?.authorization;
    if (auth != null && auth.verdict == IosAuthorizationVerdict.mismatch) {
      sb.writeln('- ${t.report.conclusion_authorization_mismatch}');
      sb.writeln('  - ${t.report.conclusion_app_id}: '
          '${auth.appIdentifier ?? '—'}');
      sb.writeln('  - ${t.report.conclusion_profile_id}: '
          '${auth.authorizedIdentifier ?? '—'}');
    }

    // ---- 最高等级的发现（按等级取前 N 条）----
    //
    // 之前这里只有「签名 + Android 加固」两行，**完全没有 iOS 分支** ——
    // 一个被注入 dylib、还挂着别人描述文件的包，结论段一个字都不提。
    // 结论段应该是「按严重程度取前几条」，不是「固定两行」。
    final findings = result.security?.findings ?? const <SecurityFinding>[];
    final ranked = findings.where((f) => !f.isMeta).toList()
      ..sort((a, b) =>
          _severityRank(a.severity).compareTo(_severityRank(b.severity)));
    if (ranked.isNotEmpty) {
      sb.writeln('- ${t.report.conclusion_top_findings}:');
      for (final finding in ranked.take(_maxConclusionFindings)) {
        final text = findingText(finding, t);
        // 发现项正文可能很长，结论段只取第一句 —— 完整内容在下文。
        final firstLine = text.split('\n').first;
        sb.writeln('  - `${finding.ruleId}` '
            '[${SecurityLabelText.severity(finding.severity)}] '
            '$firstLine');
      }
      if (ranked.length > _maxConclusionFindings) {
        sb.writeln('  - ${t.report.conclusion_more_findings(
          count: ranked.length - _maxConclusionFindings,
        )}');
      }
    }

    final android = result.android;
    if (android != null && android.mayBeHardened) {
      sb.writeln('- ${t.apk_info.hardening_summary}:');
      for (final hint in android.hardeningHints) {
        final label = hint.confidence == HintConfidence.strong
            ? t.apk_info.confidence_strong
            : t.apk_info.confidence_weak;
        sb.writeln('  - ${hint.signal.name} [$label] ${hint.evidence}');
      }
    }

    sb.writeln();
  }

  /// 结论段最多列几条发现。
  ///
  /// 3 条：一屏之内能看完，又不至于把「最严重的那件」埋在列表中部。
  static const int _maxConclusionFindings = 3;

  /// 等级排序：（最严重 → 最轻）。`unknown` 排在 `info` 之后。
  static int _severityRank(SecuritySeverity s) => switch (s) {
        SecuritySeverity.p0 => 0,
        SecuritySeverity.p1 => 1,
        SecuritySeverity.p2 => 2,
        SecuritySeverity.p3 => 3,
        SecuritySeverity.info => 4,
        // 「无法判定」不是「不严重」，但结论段先列确凿的。
        SecuritySeverity.unknown => 5,
      };

  static void _androidSection(
    StringBuffer sb,
    PackageAnalysisResult result,
    Translations t,
    ReportExtras? extras,
  ) {
    final android = result.android;
    if (android == null) return;

    sb
      ..writeln('## ${t.report.android_section}')
      ..writeln()
      ..writeln('| ${t.report.column_field} | ${t.report.column_value} | '
          '${t.report.column_status} | ${t.report.column_source} | '
          '${t.report.column_note} |')
      ..writeln('| --- | --- | --- | --- | --- |');

    _row(sb, t.apk_info.min_sdk, android.minSdkVersion);
    _row(sb, t.apk_info.target_sdk, android.targetSdkVersion);
    _row(sb, t.apk_info.max_sdk, android.maxSdkVersion);
    _row(sb, t.apk_info.debuggable, android.debuggable);
    _row(sb, t.apk_info.archive_type, android.archiveType);
    _row(sb, t.apk_info.abi, android.nativeCodes);
    _row(sb, t.apk_info.languages, android.locales);
    _row(sb, t.apk_info.screen_density, android.densities);
    _row(sb, t.apk_info.screen_size, android.supportsScreens);
    _row(sb, t.apk_info.split_apks, android.splitApks);
    _row(sb, t.apk_info.obb_files, android.obbFiles);
    _row(sb, t.apk_info.icp_filing, android.icpFiling);
    // 组件在表格里**只写数量**：下面有「### 组件 (N)」把每一条完整列出。
    //
    // 此前这里用 `<br>` 把 18 个组件拼进单元格，紧接着又列一遍 —— 一份 274 行的
    // 报告里约 40 行是纯重复，而且表格那一行会把整张表的宽度撑爆。
    _row(sb, t.apk_info.components, android.components,
        displayValue: android.components.hasValue
            ? t.apk_info.component_count(
                count: android.components.value!.length,
              )
            : null);

    // 权限现在是 `FieldValue`：只有**确实读到**才列清单。
    // 「这个来源不报权限」不能渲染成「没有声明权限」。
    final permissions = android.permissions.value ?? const <String>[];
    final facts = extras?.permissions;
    if (facts != null && facts.isNotEmpty) {
      sb
        ..writeln()
        ..writeln('### ${t.apk_info.permissions} (${facts.length})')
        ..writeln()
        ..writeln('| ${t.report.column_permission} | ${t.report.column_risk} '
            '| ${t.report.column_protection} | ${t.report.column_description} |')
        ..writeln('| --- | --- | --- | --- |');
      for (final fact in facts) {
        sb.writeln(
          '| `${_cell(fact.name)}` | ${_riskLabel(t, fact.risk)} '
          '| ${_protectionLabel(t, fact)} '
          '| ${_cell(fact.description ?? t.apk_info.permission_no_description)} |',
        );
      }
    } else if (permissions.isNotEmpty) {
      sb
        ..writeln()
        ..writeln('### ${t.apk_info.permissions} (${permissions.length})')
        ..writeln();
      for (final permission in permissions) {
        sb.writeln('- $permission');
      }
    } else if (!android.permissions.hasValue) {
      // **没读到就必须说出来。** 此前这里直接留白，读者只会得到
      // 「这个应用没有声明任何权限」这一个印象 —— 而「读失败」与
      // 「确实没声明」的结论正好相反。
      _row(sb, t.apk_info.permissions, android.permissions);
    }

    final components = android.components.value;
    if (components != null && components.isNotEmpty) {
      sb
        ..writeln()
        ..writeln('### ${t.apk_info.components} (${components.length})')
        ..writeln();
      for (final component in components) {
        sb.writeln('- ${DetailRenderer.componentLine(component, t)}');
      }
    }

    final structure = DetailRenderer.structure(android.structure, t);
    if (structure.isNotEmpty) {
      sb
        ..writeln()
        ..writeln('### ${t.apk_info.structure}')
        ..writeln()
        ..writeln('```')
        ..writeln(structure)
        ..writeln('```');
    }

    final signature = DetailRenderer.signature(android.signature, t);
    if (signature.isNotEmpty) {
      sb
        ..writeln()
        ..writeln('### ${t.apk_info.signature_info}')
        ..writeln()
        ..writeln('```')
        ..writeln(signature)
        ..writeln('```');
    }

    sb.writeln();
  }

  /// Markdown 表格单元格里的 `|` 与换行必须转义，否则一行会拆成多列。
  static String _cell(String value) =>
      value.replaceAll('|', r'\|').replaceAll('\n', ' ').trim();

  static String _riskLabel(Translations t, AndroidPermissionRisk risk) =>
      switch (risk) {
        AndroidPermissionRisk.high => t.apk_info.permission_risk_high,
        AndroidPermissionRisk.sensitive => t.apk_info.permission_risk_sensitive,
        AndroidPermissionRisk.normal => t.apk_info.permission_risk_normal,
        AndroidPermissionRisk.system => t.apk_info.permission_risk_system,
        AndroidPermissionRisk.unknown => t.apk_info.permission_risk_unknown,
      };

  /// 保护级别原文：等级 + 原始位掩码。没有记录时写 `—`，不写成 normal。
  static String _protectionLabel(Translations t, PermissionFact fact) {
    final base = fact.base;
    if (base == null) return '—';
    final label = switch (base) {
      AndroidProtectionBase.normal => t.apk_info.permission_base_normal,
      AndroidProtectionBase.dangerous => t.apk_info.permission_base_dangerous,
      AndroidProtectionBase.signature => t.apk_info.permission_base_signature,
      AndroidProtectionBase.signatureOrSystem =>
        t.apk_info.permission_base_signature_or_system,
      AndroidProtectionBase.internal => t.apk_info.permission_base_internal,
    };
    final raw = fact.raw;
    return raw == null ? label : '$label · 0x${raw.toRadixString(16)}';
  }

  static String _hitText(LibraryHit hit) {
    final details = <String>[
      if (hit.abis.isNotEmpty) hit.abis.join(', '),
      if (hit.size > 0) formatFileSize(hit.size),
    ];
    return details.isEmpty ? hit.name : '${hit.name} (${details.join(', ')})';
  }

  static void _libraryGroupLines(
    StringBuffer sb,
    String heading,
    List<LibraryGroup> groups,
  ) {
    if (groups.isEmpty) return;
    sb
      ..writeln()
      ..writeln('### $heading')
      ..writeln();
    for (final group in groups) {
      sb.writeln(
        '- ${group.label} (${group.count}): '
        '${group.hits.map(_hitText).join('; ')}',
      );
    }
  }

  /// 「SBOM 组件」一节。组件身份来自归一化后的 purl，可跨次版本比较。
  static void _sbomSection(
    StringBuffer sb,
    Translations t,
    List<Component>? components,
  ) {
    if (components == null) return;
    sb
      ..writeln()
      ..writeln('## ${t.sbom.title}')
      ..writeln();
    if (components.isEmpty) {
      sb.writeln('- ${t.base.no_data}');
      return;
    }
    sb.writeln('| ${t.sbom.column_component} | ${t.sbom.column_version} | '
        '${t.sbom.column_license} | purl |');
    sb.writeln('| --- | --- | --- | --- |');
    for (final component in components) {
      sb.writeln(
        '| ${_cell(component.name)} | '
        '${_cell(component.version ?? '-')} | '
        '${_cell(component.licenses.isEmpty ? '-' : component.licenses.join(', '))} | '
        '${_cell(component.purl ?? '-')} |',
      );
    }
    sb
      ..writeln()
      ..writeln('- ${t.sbom.license_note}');
  }

  /// 「库识别」一节。`null` 表示**没有采集**，此时整节不出现 ——
  /// 输出「未识别到 SDK」会把「没跑」说成「没有」。
  static void _librariesSection(
    StringBuffer sb,
    Translations t,
    LibraryReport? libs,
  ) {
    if (libs == null) return;
    sb
      ..writeln()
      ..writeln('## ${t.detail_tab.libraries}')
      ..writeln()
      ..writeln('- ${t.libraries.identified_sdks(count: libs.sdkCount)}')
      ..writeln('- ${t.libraries.rule_version(version: libs.dataVersion)}');
    if (libs.dexScanned) {
      sb.writeln('- ${t.report.dex_classes(count: libs.dexClasses)}');
    }
    if (libs.dexTruncated) {
      sb.writeln('- ${t.libraries.truncated(limit: 400000)}');
    }
    final tech = <String>[
      if (libs.kotlin) 'Kotlin',
      if (libs.compose) 'Jetpack Compose',
    ];
    if (tech.isNotEmpty) {
      sb.writeln('- ${t.report.tech_markers}: ${tech.join(' · ')}');
    }
    if (libs.sdkCount == 0 &&
        libs.unmatchedNative.isEmpty &&
        libs.dexClasses == 0) {
      sb
        ..writeln()
        ..writeln(t.libraries.no_hits);
    }

    _libraryGroupLines(sb, t.libraries.native_section, libs.nativeGroups);
    _libraryGroupLines(
      sb,
      t.libraries.components_section,
      libs.componentGroups,
    );
    _libraryGroupLines(sb, t.libraries.dex_section, libs.dexGroups);

    if (libs.unmatchedNative.isNotEmpty) {
      sb
        ..writeln()
        ..writeln('### ${t.libraries.unmatched_section}')
        ..writeln()
        ..writeln(t.libraries.unmatched_hint);
      for (final lib in libs.unmatchedNative) {
        sb.writeln(
          '- ${lib.name} (${lib.abi}, ${formatFileSize(lib.size)})',
        );
      }
    }
    sb.writeln();
  }

  static Map<String, dynamic> _libraryGroupJson(LibraryGroup group) => {
        'label': group.label,
        'ruleId': group.rule.id,
        'iconId': group.iconId,
        'hits': [
          for (final hit in group.hits)
            {
              'name': hit.name,
              'source': hit.source.name,
              'abis': hit.abis,
              'sizeBytes': hit.size,
              if (hit.componentType != null)
                'componentType': hit.componentType!.name,
            },
        ],
      };

  static Map<String, dynamic> _librariesJson(LibraryReport libs) => {
        'dataVersion': libs.dataVersion,
        'identifiedSdkCount': libs.sdkCount,
        'dexClasses': libs.dexClasses,
        'dexTruncated': libs.dexTruncated,
        'kotlin': libs.kotlin,
        'compose': libs.compose,
        'native': [for (final g in libs.nativeGroups) _libraryGroupJson(g)],
        'components': [
          for (final g in libs.componentGroups) _libraryGroupJson(g),
        ],
        'dex': [for (final g in libs.dexGroups) _libraryGroupJson(g)],
        'unmatchedNative': [
          for (final NativeLibraryEntry lib in libs.unmatchedNative)
            {'name': lib.name, 'abi': lib.abi, 'sizeBytes': lib.size},
        ],
      };

  static void _iosSection(
    StringBuffer sb,
    PackageAnalysisResult result,
    Translations t,
  ) {
    final ios = result.ios;
    if (ios == null) return;

    sb
      ..writeln('## ${t.report.ios_section}')
      ..writeln()
      ..writeln('| ${t.report.column_field} | ${t.report.column_value} | '
          '${t.report.column_status} | ${t.report.column_source} | '
          '${t.report.column_note} |')
      ..writeln('| --- | --- | --- | --- | --- |');

    _row(sb, t.ios_info.bundle_id, ios.bundleIdentifier);
    _row(sb, t.ios_info.executable, ios.executableName);
    _row(sb, t.ios_info.minimum_os, ios.minimumOSVersion);
    // 设备类型走 DetailRenderer 的本地化映射，而不是把 `1`、`2` 直接印出来 ——
    // 报告是给人看的，`[1, 2]` 需要读者自己记 Apple 的枚举。
    _row(sb, t.ios_info.device_family, ios.deviceFamily,
        displayValue: ios.deviceFamily.hasValue
            ? DetailRenderer.deviceFamily(ios.deviceFamily.value, t)
            : null);
    _row(sb, t.ios_info.queries_schemes, ios.queriesSchemes);
    _row(sb, t.ios_info.required_capabilities, ios.requiredDeviceCapabilities);
    _row(sb, t.ios_info.url_schemes, ios.urlSchemes);
    _row(sb, t.ios_info.background_modes, ios.backgroundModes);
    _row(sb, t.ios_info.icon_section, ios.icons,
        displayValue: ios.icons.hasValue
            ? _iconConfigSummary(ios.icons.value!, t)
            : null);

    if (ios.unavailableReason != null) {
      sb
        ..writeln()
        ..writeln('> ${t.ios_info.unavailable}: ${ios.unavailableReason}');
    }

    final binary = DetailRenderer.iosExecutable(ios.executable, t);
    if (binary.isNotEmpty) {
      sb
        ..writeln()
        ..writeln('### ${t.ios_info.binary_section}')
        ..writeln()
        ..writeln('```')
        ..writeln(binary)
        ..writeln('```');
    }

    final container = DetailRenderer.iosContainer(ios.container, t);
    if (container.isNotEmpty) {
      sb
        ..writeln()
        ..writeln('### ${t.ios_info.container_section}')
        ..writeln()
        ..writeln('```')
        ..writeln(container)
        ..writeln('```');
    }

    final nested = DetailRenderer.iosNestedBinaries(ios.nestedBinaries, t);
    if (nested.isNotEmpty) {
      sb
        ..writeln()
        ..writeln('### ${t.ios_info.nested_binaries}')
        ..writeln()
        ..writeln('```')
        ..writeln(nested)
        ..writeln('```');
    }

    final signature = DetailRenderer.iosSignature(ios, t);
    if (signature.isNotEmpty) {
      sb
        ..writeln()
        ..writeln('### ${t.ios_info.signature_section}')
        ..writeln()
        ..writeln('```')
        ..writeln(signature)
        ..writeln('```');
    }

    // codesign 的结论与原始输出 —— 结论是「无法确认」时，原因只在这里。
    sb
      ..writeln()
      ..writeln('### ${t.ios_info.codesign_section}')
      ..writeln()
      ..writeln('```')
      ..writeln(DetailRenderer.iosCodeSign(ios.codeSign, t))
      ..writeln('```')
      ..writeln();
  }

  /// 安全检测章节。
  /// **能力视图**：按检测主题聚合发现项。
  ///
  /// 一条真实包上，`ANDROID-SPECIAL-ACCESS`、`ANDROID-RULE-A`、
  /// `ANDROID-CRYPTO-THEFT-RISK` 可能同时在说「无障碍能力」，但它们在报告里
  /// 是并列的三条 —— 读者要自己串。这里按**主题**（`SecurityCategory`，
  /// 引擎自带的字段）聚合一次，回答的是「这个应用在哪些方向上被点名最多」。
  ///
  /// 刻意只做聚合、不做加权：给主题打分等于把「P2 + P3 + info」折算成一个
  /// 分数，而那个折算规则没法解释给用户听。
  static void _capabilityOverview(
    StringBuffer sb,
    List<SecurityFinding> findings,
    Translations t,
  ) {
    final groups = capabilityGroups(findings);
    if (groups.isEmpty) return;

    sb
      ..writeln('### ${t.security.capability_overview}')
      ..writeln()
      ..writeln(
          '| ${t.security.capability_theme} | ${t.security.capability_count} | '
          '${t.security.capability_rules} |')
      ..writeln('|---|---|---|');
    for (final group in groups) {
      sb.writeln('| ${_categoryLabel(group.category, t)} | ${group.count} | '
          '${group.rules.join(', ')} |');
    }
    sb
      ..writeln()
      ..writeln(t.security.capability_hint)
      ..writeln();
  }

  /// 能力视图的分组：按主题聚合发现项（排除元信息与否定结论），按
  /// 「最高等级 → 条数」排序。
  ///
  /// 少于两个主题时返回空 —— 只有一个主题时聚合没有信息量。Markdown 与
  /// HTML 共用同一份分组，不各算一遍。
  static List<CapabilityGroup> capabilityGroups(
    List<SecurityFinding> findings,
  ) {
    // **排除元信息与否定结论。** `ANDROID-RULE-F`（「本次没找到上传特征」）
    // 与 `IOS-SCAN-COVERAGE` 都带 category，但它们不是发现；让它们参与聚合，
    // 「未发现上传」会在表里显示成「数据外发 1 条」——否定结论被读成风险。
    final real = findings.where((f) => !f.isMeta).toList();
    if (real.isEmpty) return const [];

    final groups = <SecurityCategory, List<SecurityFinding>>{};
    for (final finding in real) {
      (groups[finding.category] ??= []).add(finding);
    }
    if (groups.length < 2) return const [];

    // 按「最高等级 → 条数」排序：先看最严重的。
    int rank(SecuritySeverity s) => switch (s) {
          SecuritySeverity.p0 => 0,
          SecuritySeverity.p1 => 1,
          SecuritySeverity.p2 => 2,
          SecuritySeverity.p3 => 3,
          SecuritySeverity.info => 4,
          // 「无法判定」排最后：它不是「不严重」，而是「不知道」——
          // 放在最前面会让加固包的整张表都被 unknown 占据。
          SecuritySeverity.unknown => 5,
        };
    final ordered = groups.entries.toList()
      ..sort((a, b) {
        final ra = a.value.map((f) => rank(f.severity)).reduce(
              (x, y) => x < y ? x : y,
            );
        final rb = b.value.map((f) => rank(f.severity)).reduce(
              (x, y) => x < y ? x : y,
            );
        if (ra != rb) return ra.compareTo(rb);
        return b.value.length.compareTo(a.value.length);
      });

    return [
      for (final entry in ordered)
        CapabilityGroup(
          category: entry.key,
          count: entry.value.length,
          rules: entry.value.map((f) => f.ruleId).toSet().toList()..sort(),
        ),
    ];
  }

  /// 跨主题的能力聚合：把不同主题、不同规则指向的同一能力合并成一行。
  ///
  /// 与上方按主题的「能力视图」分工：主题视图按引擎的 `category` 计数；
  /// 这里按「涉及的能力」（无障碍、剪贴板、相册、上传…）归并 —— 例如
  /// `IOS-CAMERA`、`IOS-RULE-B` 与 `IOS-RULE-C` 都指向相机/图片，
  /// `IOS-RULE-G` 的 `sources` 可能同时提到通讯录与上传。**只做归并，
  /// 不做判定**：具备能力不等于被滥用，等级仍看具体发现。
  static void _capabilityAggregation(
    StringBuffer sb,
    List<SecurityFinding> findings,
    Translations t,
  ) {
    final hits = aggregateCapabilities(findings);
    if (hits.isEmpty) return;

    sb
      ..writeln('### ${t.security.capability_aggregate_title}')
      ..writeln()
      ..writeln('| ${t.security.capability_column_capability} | '
          '${t.security.capability_column_severity} | '
          '${t.security.capability_count} | '
          '${t.security.capability_rules} |')
      ..writeln('|---|---|---|---|');
    for (final hit in hits) {
      sb.writeln('| ${capabilityLabel(hit.capability, t)} | '
          '${SecurityLabelText.severity(hit.highestSeverity)} | '
          '${hit.count} | ${hit.rules.join(', ')} |');
    }
    sb
      ..writeln()
      ..writeln(t.security.capability_aggregate_hint)
      ..writeln();
  }

  /// 加固包范围提示：检测到 `ANDROID-PACKER` 时返回标题与正文，否则 `null`。
  ///
  /// 加固包上规则集体沉默，「没报」最容易被读成「没问题」—— 安全页横幅、
  /// Markdown 与 HTML 三处共用同一段文案与同一判据。**只看 `ANDROID-PACKER`
  /// 这条发现**，不看 `hardeningHints`：那些是弱线索（多 DEX、异常 so 名），
  /// 未加固的现代应用也会命中，拿它挂横幅等于制造假警告。
  static ({String title, String body})? hardeningBanner(
    List<SecurityFinding> findings,
    Translations t,
  ) {
    for (final finding in findings) {
      if (finding.ruleId != 'ANDROID-PACKER' || finding.isMeta) continue;
      final names = _joinNames(finding.messageArgs['names'], t) ?? '—';
      return (
        title: t.security.packer_banner_title,
        body: t.security.packer_banner_body(names: names),
      );
    }
    return null;
  }

  /// 主题名的本地化。
  static String _categoryLabel(SecurityCategory category, Translations t) {
    final c = t.security.categories;
    return switch (category) {
      SecurityCategory.photoAccess => c.photoAccess,
      SecurityCategory.ocrImage => c.ocrImage,
      SecurityCategory.dataExfiltration => c.dataExfiltration,
      SecurityCategory.network => c.network,
      SecurityCategory.thirdPartySdk => c.thirdPartySdk,
      SecurityCategory.backgroundTask => c.backgroundTask,
      SecurityCategory.deviceData => c.deviceData,
      SecurityCategory.configuration => c.configuration,
      SecurityCategory.cryptoAsset => c.cryptoAsset,
      SecurityCategory.other => c.other,
    };
  }

  static void _securitySection(
    StringBuffer sb,
    PackageAnalysisResult result,
    Translations t,
  ) {
    final security = result.security;
    if (security == null) return;

    sb
      ..writeln('## ${t.security.title}')
      ..writeln();

    // 加固包：先把「以下结论的覆盖率很低」说在最前面，再列结论。
    if (hardeningBanner(security.findings, t) case final banner?) {
      sb
        ..writeln('> **${banner.title}**')
        ..writeln('>')
        ..writeln('> ${banner.body}')
        ..writeln();
    }

    if (security.findings.isEmpty) {
      sb.writeln(t.security.no_findings);
      sb.writeln();
    }

    _capabilityOverview(sb, security.findings, t);
    _capabilityAggregation(sb, security.findings, t);

    if (security.cryptoTheft case final assessment?) {
      _cryptoTheftSection(sb, assessment, t);
    }

    if (security.seal case final seal?) {
      _sealSection(sb, seal, t);
    }

    if (security.baseline case final baseline?) {
      _baselineSection(sb, baseline, t);
    }

    for (final finding in security.findings) {
      sb.writeln(
          '### ${finding.ruleId} [${SecurityLabelText.severity(finding.severity)}]');
      sb.writeln();
      sb.writeln('- **${t.security.findings}:** ${findingText(finding, t)}');
      sb.writeln('- **${t.report.label_confidence}:** '
          '${SecurityLabelText.confidence(finding.confidence, t)}');
      // 数据流三段：只写有值的那几段。
      //
      // 界面（`SecurityFindingCard`）早就显示来源与去向，报告里却一直没有 ——
      // 同一份发现，导出成文件就少了两条最关键的信息。中间处理这一段是
      // B-5 新加的（`ANDROID-RULE-C` 的「同一方法体」分支会填）。
      final flow = <String>[
        if (finding.dataSource != null)
          '${t.security.data_flow_source}: ${finding.dataSource}',
        if (finding.dataTransform != null)
          '${t.security.data_flow_transform}: ${finding.dataTransform}',
        if (finding.dataSink != null)
          '${t.security.data_flow_sink}: ${finding.dataSink}',
      ];
      if (flow.isNotEmpty) {
        sb.writeln('- **${t.security.data_flow}:** ${flow.join(' → ')}');
      }
      if (finding.evidence.isNotEmpty) {
        sb.writeln('- **${t.report.label_evidence}:**');
        for (final ev in finding.evidence) {
          sb.writeln('  - ${evidenceSourceLabel(ev.source.name, t)} '
              '(${locationText(ev, t)}): ${detailText(ev, t)}');
        }
      }
      final recommendation = recommendationText(finding, t);
      if (recommendation.isNotEmpty) {
        sb.writeln('- **${t.report.label_recommendation}:** $recommendation');
      }
      final verification = verificationText(finding, t);
      if (verification != null && verification.isNotEmpty) {
        sb.writeln('- **${t.security.verify.title}:** $verification');
      }
      final limitation = limitationText(finding, t);
      if (limitation != null && limitation.isNotEmpty) {
        sb.writeln('- **${t.report.label_limitation}:** $limitation');
      }
      sb.writeln();
    }

    // 方法论层面的局限**照实列出**，但不再拿它当「有缺口」的门闩：
    // 两个引擎都无条件追加至少两条，用 `hasCoverageGaps` 当条件会让这一节
    // 永远出现，读者很快学会跳过它。真正的缺口由上面的覆盖表回答。
    if (security.hasDeclaredLimitations) {
      sb.writeln('### ${t.security.limitations}');
      sb.writeln();
      for (final limit in security.limitations) {
        sb.writeln('- ${limitationNoteText(limit, t)}');
      }
      sb.writeln();
    }
  }

  /// Markdown 的「盗 U 风险」小节。
  ///
  /// 与 JSON 的 `security.cryptoTheft` 同源：五段链、缺失环节、基线状态、
  /// 下一步动作都来自同一个 [CryptoTheftAssessment]，不在报告里重新判级。
  static void _cryptoTheftSection(
    StringBuffer sb,
    CryptoTheftAssessment assessment,
    Translations t,
  ) {
    sb
      ..writeln('## ${t.security.crypto_risk.title}')
      ..writeln();
    sb.writeln('- **${t.theft.chain_title}:** '
        '${DetailRenderer.cryptoTheftLevelLabel(assessment.level, t)} '
        '(${SecurityLabelText.severity(assessment.severity)}/'
        '${SecurityLabelText.confidence(assessment.confidence, t)})');
    if (assessment.score != null) {
      sb.writeln('- **${t.theft.score}:** '
          '${assessment.score}/100');
    }
    sb.writeln('- ${t.theft.not_a_verdict}');
    sb.writeln();
    sb
      ..writeln('### ${t.theft.chain_title}')
      ..writeln();
    for (final entry in assessment.chain) {
      final supported =
          entry.supported ? t.theft.stage_supported : t.theft.stage_missing;
      sb.writeln('- **${_stageLabel(entry.stage, t)}:** $supported');
      if (entry.ruleIds.isNotEmpty) {
        sb.writeln('  - ${t.theft.rules_label}: ${entry.ruleIds.join(', ')}');
      }
      if (entry.evidence.isNotEmpty) {
        for (final ev in entry.evidence.take(3)) {
          sb.writeln('  - ${evidenceSourceLabel(ev.source.name, t)} '
              '(${locationText(ev, t)}): ${detailText(ev, t)}');
        }
      }
    }
    if (assessment.missing.isNotEmpty) {
      sb
        ..writeln()
        ..writeln('### ${t.theft.missing_title}')
        ..writeln();
      for (final missing in assessment.missing) {
        sb.writeln('- ${_stageLabel(missing.stage, t)}: '
            '${_missingLabel(missing.whyCode, t)}');
      }
    }
    sb
      ..writeln()
      ..writeln('### ${t.theft.stage_family}')
      ..writeln();
    final baseline = assessment.baselineEntryId;
    sb.writeln(
        '- ${baseline == null ? t.theft.baseline_none : '${t.theft.baseline_match} ($baseline)'}');
    sb
      ..writeln()
      ..writeln('### ${t.theft.next_title}')
      ..writeln();
    sb.writeln('- ${t.theft.next_clipboard}');
    sb.writeln('- ${t.theft.next_signature}');
    sb.writeln('- ${t.theft.next_official}');
    sb.writeln();
  }

  static String _stageLabel(ChainStage stage, Translations t) =>
      switch (stage) {
        ChainStage.capability => t.theft.stage_capability,
        ChainStage.source => t.theft.stage_source,
        ChainStage.injection => t.theft.stage_injection,
        ChainStage.payload => t.theft.stage_payload,
        ChainStage.family => t.theft.stage_family,
      };

  static String _missingLabel(String whyCode, Translations t) =>
      switch (whyCode) {
        'missing.noCapability' => t.theft.missing_noCapability,
        'missing.noSource' => t.theft.missing_noSource,
        'missing.noInjection' => t.theft.missing_noInjection,
        'missing.noPayload' => t.theft.missing_noPayload,
        'missing.shellPacked' => t.theft.missing_shellPacked,
        'missing.noBaseline' => t.theft.missing_noBaseline,
        final other => other,
      };

  /// Markdown 的密封校验小节。
  static void _sealSection(StringBuffer sb, SealCheck seal, Translations t) {
    sb
      ..writeln('### ${t.theft.seal_title}')
      ..writeln();
    sb.writeln('- **${t.report.column_status}:** ${_sealLabel(seal.state, t)} '
        '(${t.theft.seal_checked(checked: seal.entriesChecked, total: seal.entriesTotal)})');
    for (final check in seal.checks.take(5)) {
      if (check.state == SealState.verified) continue;
      sb.writeln('- `${check.path}`: ${_sealLabel(check.state, t)} '
          '(${check.algorithm})');
    }
    if (seal.noteCodes.isNotEmpty) {
      sb.writeln('- ${seal.noteCodes.join(', ')}');
    }
    sb.writeln();
  }

  static String _sealLabel(SealState state, Translations t) => switch (state) {
        SealState.verified => t.theft.seal_verified,
        SealState.mismatch => t.theft.seal_mismatch,
        SealState.entryMissing => t.theft.seal_entry_missing,
        SealState.unsealed => t.theft.seal_unsealed,
        SealState.notChecked => t.theft.seal_not_checked,
        SealState.unknown => t.theft.seal_unknown,
      };

  /// Markdown 的官方基线小节。
  static void _baselineSection(
    StringBuffer sb,
    BaselineMatch baseline,
    Translations t,
  ) {
    sb
      ..writeln('### ${t.theft.baseline_title}')
      ..writeln();
    sb.writeln('- **${t.report.column_status}:** '
        '${_baselineLabel(baseline.status, t)}'
        '${baseline.entryId == null ? '' : ' (${baseline.entryId})'}');
    if (baseline.expectedFingerprintPrefixes.isNotEmpty) {
      sb.writeln('- ${t.theft.baseline_expected}: '
          '${baseline.expectedFingerprintPrefixes.join(', ')}');
      sb.writeln('- ${t.theft.baseline_actual}: '
          '${baseline.actualFingerprintPrefixes.join(', ')}');
    }
    if (baseline.noteCodes.isNotEmpty) {
      sb.writeln('- ${baseline.noteCodes.join(', ')}');
    }
    sb.writeln();
  }

  static String _baselineLabel(BaselineStatus status, Translations t) =>
      switch (status) {
        BaselineStatus.match => t.theft.baseline_match,
        BaselineStatus.mismatch => t.theft.baseline_mismatch,
        BaselineStatus.noBaseline => t.theft.baseline_none,
        BaselineStatus.unavailable => t.theft.baseline_unavailable,
      };

  /// 明确列出**没做的检查**。
  ///
  /// 这一节存在的唯一理由：报告里出现空白时，读者必须能分辨那是「查了没有」
  /// 还是「根本没查」。规范第五、七步反复强调的正是这一点。
  static void _limitations(
    StringBuffer sb,
    PackageAnalysisResult result,
    Translations t,
  ) {
    final items = reportLimitations(result, t);
    if (items.isEmpty) return;

    sb
      ..writeln('## ${t.report.limitations}')
      ..writeln();
    for (final item in items) {
      sb.writeln('- $item');
    }
    sb.writeln();
  }

  /// 报告级的「未执行 / 无法确认」清单。
  ///
  /// 从 Markdown 章节里抽出来，供 Markdown 与 JSON **共用** —— 两边各写
  /// 一套判定迟早会漂移成两种说法，而这一节的价值恰恰是「同一份分析结果
  /// 在哪儿看都一样」。
  ///
  /// 注意它与 `SecurityAnalysisResult.limitations` 不是一回事：
  /// 这里说的是「哈希没算」「签名没验」「iOS 分析没跑」这类**整块缺失**，
  /// 安全引擎的 limitations 说的是引擎内部的覆盖不足。
  static List<String> reportLimitations(
    PackageAnalysisResult result,
    Translations t,
  ) =>
      [for (final fact in reportLimitationFacts(result, t)) fact.text];

  /// [reportLimitations] 的**带 code 版本**：JSON 用这个。
  ///
  /// 只用句子，消费方想按类别统计或抑制某类提示就只能匹配翻译后的文本 ——
  /// 换语言即失效。code 是稳定的，`text` 是给人读的回退（与 findings 同一套
  /// 「code + 文本」双写约定，schema v15 起统一）。
  static List<({String code, String text})> reportLimitationFacts(
    PackageAnalysisResult result,
    Translations t,
  ) {
    final items = <({String code, String text})>[];

    if (!result.sha256.hasValue) {
      items.add(
          (code: 'report.hash_not_computed', text: t.report.limitation_hash));
    }

    if (result.platform == PackagePlatform.android &&
        result.android?.signature == null) {
      items.add((
        code: 'report.signature_not_analyzed',
        text: t.report.limitation_signature,
      ));
    }

    if (result.security == null) {
      items.add((
        code: 'report.security_not_analyzed',
        text: t.report.limitation_security,
      ));
    }

    if (result.platform == PackagePlatform.ios) {
      final ios = result.ios;
      if (ios == null || ios.unavailableReason != null) {
        items.add((
          code: 'report.ios_analysis_missing',
          text: t.report.limitation_ios_analysis,
        ));
      } else if (ios.codeSign == null) {
        items.add((
          code: 'report.codesign_not_analyzed',
          text: t.report.limitation_codesign,
        ));
      } else if (!ios.codeSign!.status.hasConclusiveResult) {
        items.add((
          code: 'report.codesign_inconclusive',
          text: t.report.limitation_codesign_inconclusive,
        ));
      }
    }

    return items;
  }

  /// 静态提取到的网络端点。
  ///
  /// 没有端点时**整节不出现**（而不是留一节空白）：空一节会被读成
  /// 「这一节没内容」，而真实含义是「本次没有提取到」—— 后者由覆盖一节
  /// 与未覆盖范围说明负责。
  static void _networkSection(
    StringBuffer sb,
    PackageAnalysisResult result,
    Translations t,
  ) {
    final network = result.security?.network;
    if (network == null || network.isEmpty) return;

    sb
      ..writeln('## ${t.report.network_section}')
      ..writeln();
    if (network.domains.isNotEmpty) {
      sb
        ..writeln('### ${t.report.network_domains} '
            '(${network.domains.length})')
        ..writeln();
      for (final domain in network.domains) {
        sb.writeln('- ${_escape(domain)}');
      }
      sb.writeln();
    }
    if (network.ips.isNotEmpty) {
      sb
        ..writeln('### ${t.report.network_ips} (${network.ips.length})')
        ..writeln();
      for (final ip in network.ips) {
        sb.writeln('- ${_escape(ip)}');
      }
      sb.writeln();
    }
    if (network.derivedClues.isNotEmpty) {
      sb
        ..writeln('### '
            '${t.security.network_derived_title(count: network.derivedClues.length)}')
        ..writeln()
        ..writeln(t.security.network_derived_note)
        ..writeln();
      for (final clue in network.derivedClues) {
        final source = clue.sourcePath == null ? '' : ' (${clue.sourcePath})';
        sb.writeln('- ${_escape(clue.value)} — '
            '${networkDecodeEncodingLabel(clue.encoding.name, t)}$source');
      }
      sb.writeln();
    }
    sb
      ..writeln(t.report.network_hint)
      ..writeln();
  }

  /// **逐维度**的分析覆盖。
  ///
  /// 与 [_limitations] 分开：那是「报告级的未执行说明」（一句一句的话），
  /// 这里是结构化数据。两者一起看才知道「哪个维度没覆盖」以及「为什么」。
  static void _coverage(
    StringBuffer sb,
    PackageAnalysisResult result,
    Translations t,
  ) {
    final coverage = result.security?.coverage;
    if (coverage == null || coverage.isEmpty) return;

    sb
      ..writeln('## ${t.coverage.title}')
      ..writeln()
      ..writeln(coverageSummary(coverage, t))
      ..writeln();

    sb
      ..writeln(
          '| ${t.coverage.column_dimension} | ${t.coverage.column_status} '
          '| ${t.coverage.column_amount} | ${t.coverage.column_note} |')
      ..writeln('| --- | --- | --- | --- |');
    for (final entry in coverage.entries) {
      sb.writeln('| ${_escape(coverageDimensionLabel(entry.id, t))} '
          '| ${coverageStatusText(entry.status, t)} '
          '| ${entry.ratioText ?? '—'} '
          '| ${_escape(coverageNote(entry, t) ?? '')} |');
    }
    sb
      ..writeln()
      ..writeln(t.coverage.hint)
      ..writeln();
  }

  /// 分包（XAPK / APKM / APKS）一致性。
  ///
  /// **只有查过分包才出现** —— `splitConsistency` 为 `null` 表示「没查」
  ///（单 APK，或本次未做这项检查），此时不渲染空章节：一个空的「分包一致性」
  /// 小节会被读成「查了没问题」。
  ///
  /// 与「解析诊断」分开：那里是给人读的句子，这里是结构化结论
  ///（比对了几个、有几个不一致、有没有没查到的）。
  /// 敏感信息小节。**只写脱敏值与指纹**：报告会被导出、归档、发给别人，
  /// 明文一旦写进来就再也收不回去。
  /// 离线漏洞匹配。
  ///
  /// 只写「查过」的结论：`null` 时整节不出现（调用方不传就是不查）。
  /// 库条数为 0 时也要说清楚是「库里没有」而不是「包是干净的」。
  static void _vulnerabilitySection(
    StringBuffer sb,
    Translations t,
    VulnerabilityScanReport? report,
  ) {
    if (report == null) return;
    sb
      ..writeln()
      ..writeln('## ${t.vuln.title}')
      ..writeln()
      ..writeln(
        t.vuln.checked_components(
          checked: report.componentCount,
          database: report.vulnerabilityCount,
        ),
      );
    if (report.hits.isEmpty) {
      sb
        ..writeln()
        ..writeln(t.vuln.none_found)
        ..writeln()
        ..writeln('> ${t.vuln.none_found_hint}');
      return;
    }
    sb
      ..writeln()
      ..writeln('| ID | ${t.vuln.title} | severity | CVSS | coordinate |')
      ..writeln('| --- | --- | --- | --- | --- |');
    for (final hit in report.hits) {
      final vulnerability = hit.match.vulnerability;
      final summary = (vulnerability.summary ?? '—').replaceAll('|', r'\|');
      sb.writeln(
        '| ${vulnerability.id} | $summary | ${hit.severity} '
        '| ${_cvssCell(vulnerability)} | `${hit.coordinate}` |',
      );
    }
  }

  /// Markdown 的 CVSS 单元格：分数只来自数据源，向量原样展示。
  static String _cvssCell(OfflineVulnerability vulnerability) {
    final score = vulnerability.cvssScore;
    final vector = vulnerability.cvssVector;
    if (score == null && vector == null) return '—';
    final parts = <String>[
      if (score != null) score.toStringAsFixed(1),
      if (vector != null) vector,
    ];
    return _cell(parts.join(' · '));
  }

  static void _secretsSection(
    StringBuffer sb,
    Translations t,
    List<SecretMatch>? secrets,
  ) {
    if (secrets == null || secrets.isEmpty) return;
    sb
      ..writeln()
      ..writeln('## ${t.secrets.title}')
      ..writeln()
      ..writeln(t.secrets.heuristic_note)
      ..writeln()
      ..writeln('| ${t.secrets.column_kind_value} | '
          '${t.secrets.column_location_fingerprint} |')
      ..writeln('| --- | --- |');
    for (final match in secrets) {
      sb.writeln(
        '| ${_cell(SecurityLabelText.secretKind(match.kind, t))} · '
        '${_cell(match.redactedValue)} '
        '| ${_cell(match.location)} · ${_cell(match.id)} |',
      );
    }
  }

  static void _dispositionsSection(
    StringBuffer sb,
    Translations t,
    Map<String, String>? dispositions,
  ) {
    if (dispositions == null || dispositions.isEmpty) return;
    sb
      ..writeln()
      ..writeln('## ${t.report.dispositions}')
      ..writeln()
      ..writeln(t.report.disposition_hint)
      ..writeln()
      ..writeln('| ${t.report.dispositions} | ${t.report.disposition_count} |')
      ..writeln('| --- | --- |');
    final grouped = <String, int>{};
    for (final value in dispositions.values) {
      grouped[value] = (grouped[value] ?? 0) + 1;
    }
    for (final entry in grouped.entries) {
      sb.writeln('| ${_cell(entry.key)} | ${entry.value} |');
    }
  }

  static List<Map<String, Object?>> _secretsJson(List<SecretMatch> secrets) => [
        for (final match in secrets)
          {
            'fingerprint': match.id,
            'ruleId': match.ruleId,
            'kind': match.kind.name,
            'confidence': match.confidence.name,
            'redactedValue': match.redactedValue,
            'valueSha256': match.valueSha256,
            'location': match.location,
            'context': match.contextRedacted,
          },
      ];

  static void _splitConsistency(
    StringBuffer sb,
    PackageAnalysisResult result,
    Translations t,
  ) {
    final split = result.splitConsistency;
    if (split == null) return;

    sb
      ..writeln('## ${t.report.split_section}')
      ..writeln()
      ..writeln(t.report
          .split_checked(checked: split.checkedCount, total: split.totalCount))
      ..writeln();

    if (split.isFullyChecked) {
      sb.writeln('- ${t.report.split_all_checked}');
    } else {
      sb.writeln('- ${t.report.split_unchecked(count: split.uncheckedCount)}');
    }

    if (split.hasIssues) {
      sb.writeln('- ${t.report.split_issue_count(count: split.issues.length)}');
      sb.writeln();
      for (final issue in split.issues) {
        sb.writeln('- ${_escape(issue)}');
      }
    } else {
      sb.writeln('- ${t.report.split_no_issues}');
    }

    sb
      ..writeln()
      ..writeln(t.report.split_note)
      ..writeln();
  }

  /// 覆盖情况的汇总句。UI 与 Markdown 共用 —— 两处各写一遍必然漂移。
  static String coverageSummary(AnalysisCoverage coverage, Translations t) {
    final applicable = coverage.applicable;
    final covered = [
      for (final e in applicable)
        if (e.status == CoverageStatus.covered) e,
    ].length;
    if (applicable.isEmpty) return t.coverage.no_gaps;
    final head =
        t.coverage.summary(covered: covered, applicable: applicable.length);
    if (covered == applicable.length) {
      // 分隔符与括号都走 i18n。此前这里是写死的中文全角「；」与「（）」，
      // 英文报告里会长成 `fully covered；2 dimensions have gaps`。
      return '$head${t.coverage.summary_join}${t.coverage.all_covered}';
    }
    return '$head${t.coverage.summary_join}'
        '${t.coverage.gap_count(count: coverage.gaps.length)}';
  }

  /// 覆盖维度的**本地化名字**。
  ///
  /// [CoverageEntry.id] 是给程序用的稳定标识（`android.dex.strings`），
  /// 不该直接给用户看。UI 与 Markdown 都走这一个函数 —— 两处各写一份映射，
  /// 迟早会出现「界面是中文、报告是英文」这种互相矛盾的呈现。
  ///
  /// 认不出的 id **原样返回**：宁可显示一个机器标识，也不要显示空白或
  /// 「未知维度」—— 后者会让「新增了维度但忘了补文案」变得不可见。
  static String coverageDimensionLabel(String id, Translations t) {
    final d = t.coverage.dimensions;
    return switch (id) {
      'android.manifest' => d.android_manifest,
      'android.permissions' => d.android_permissions,
      'android.dex.structure' => d.android_dex_structure,
      'android.dex.strings' => d.android_dex_strings,
      // 与 `android.dex.strings` 是两个维度：那个是「裸字节里扫了多少」，
      // 这个是「string_ids 里解出了多少」。此前漏了这一格，6 种语言的界面
      // 与 Markdown 都直接显示 `android.dex.unicodeStrings`。
      'android.dex.unicodeStrings' => d.android_dex_unicodeStrings,
      'android.dex.methodReferences' => d.android_dex_methodReferences,
      'android.dex.callSites' => d.android_dex_callSites,
      'android.nativeSymbols' => d.android_nativeSymbols,
      'android.nativeHardening' => d.android_nativeHardening,
      'android.sdkInventory' => d.android_sdkInventory,
      'android.arsc' => d.android_arsc,
      'android.cleartextPolicy' => d.android_cleartextPolicy,
      'android.signature' => d.android_signature,
      // Stage B 新增的结构化证据维度。
      'android.artifacts' => d.android_artifacts,
      'android.payloadProbe' => d.android_payloadProbe,
      'android.loadGraph' => d.android_loadGraph,
      'android.nativeLibraries' => d.android_nativeLibraries,
      'android.splitSampling' => d.android_splitSampling,
      'ios.infoPlist' => d.ios_infoPlist,
      'ios.usageDescriptions' => d.ios_usageDescriptions,
      'ios.privacyManifest' => d.ios_privacyManifest,
      'ios.executables' => d.ios_executables,
      'ios.encryption' => d.ios_encryption,
      'ios.macho.strings' => d.ios_macho_strings,
      'ios.unicodeStrings' => d.ios_unicodeStrings,
      'ios.machoSites' => d.ios_machoSites,
      'ios.assets' => d.ios_assets,
      'ios.nativeSymbols' => d.ios_nativeSymbols,
      'ios.entitlements' => d.ios_entitlements,
      'ios.signature' => d.ios_signature,
      _ => id,
    };
  }

  /// 发现项的**本地化正文**。
  ///
  /// 引擎产出的是 [SecurityFinding.messageCode]（稳定 id）+ `finding`（英文回退）
  /// —— 引擎层不依赖 slang。这里按 code 取本地化文案，**认不出来就回退原文**。
  ///
  /// **迁移是增量的**：没填 `messageCode` 的发现项直接返回原文（目前可能是中文），
  /// 因此任何时刻都不会出现「英文界面下一半中文一半英文」的中间态。
  static String findingText(SecurityFinding finding, Translations t) {
    final code = finding.messageCode;
    if (code == null) return finding.finding;

    final f = t.security.finding_texts;
    final key = finding.messageArgs['key'];
    final bundle = finding.messageArgs['bundle'];
    final count = finding.messageArgs['count'];
    final schemes = finding.messageArgs['schemes'];
    // 主动请求权限的 API 名单（`PHPhotoLibrary` 这类专有名词，不翻译）。
    final apis = _joinNames(finding.messageArgs['apis'], t);
    final capability = finding.messageArgs['capability'];
    // 恶意代码指标的信号 id 列表。
    final signals = finding.messageArgs['signals'];
    // 加密资产规则里写死的链上地址条数。
    final addressCount = finding.messageArgs['addressCount'];
    // 「静态分析没看全」的地方（预算截断 / 原生库疑似加壳）。
    final blindSpots = finding.messageArgs['blindSpots'];
    // ATS 例外里「真正放宽了」的域名数。
    final weakened = finding.messageArgs['weakened'];
    // 证书固定涉及的域名（`<pin-set>` 所在域）。
    final domains = finding.messageArgs['domains'];
    // 引用表的两个计数。
    final classes = finding.messageArgs['classes'];
    final selectors = finding.messageArgs['selectors'];
    final total = finding.messageArgs['total'];
    final scanned = finding.messageArgs['scanned'];
    final bytes = finding.messageArgs['bytes'];
    // 规则 F 的「扫了多少」：截断时必须写进正文，否则读者会把
    // 「只扫了 47%」读成「这个应用不上传」。
    final scannedBytes = finding.messageArgs['scannedBytes'];
    final totalBytes = finding.messageArgs['totalBytes'];
    final percent = finding.messageArgs['percent'];
    final skippedDex = finding.messageArgs['skippedDex'];
    final unanalysedDex = finding.messageArgs['unanalysedDex'];
    // iOS 规则 F 的同类参数：超预算的可执行文件数、完全没读到的个数。
    final overBudget = finding.messageArgs['overBudget'];
    final unread = finding.messageArgs['unread'];
    // FairPlay：密文可执行文件数量（规则 F 的加密分支）。
    final encrypted = finding.messageArgs['encrypted'];
    final uncovered = finding.messageArgs['uncovered'];
    final modes = finding.messageArgs['modes'];
    final name = finding.messageArgs['name'];
    final sources = _sourcesText(finding.messageArgs['sources'], t);
    final names = _joinNames(finding.messageArgs['names'], t);
    final symbols = _nativeSymbolsText(finding.messageArgs['symbols'], t);
    final parts = _evidencePartsText(finding.messageArgs['parts'], t);
    final inputClues = _joinNames(finding.messageArgs['inputClues'], t);
    final ocrClues = _joinNames(finding.messageArgs['ocrClues'], t);
    final note = _verdictNoteText(
      finding.messageArgs['noteCode'],
      finding.messageArgs['noteArgs'],
      t,
    );
    final rule = name is String ? _permissionRuleText(name, t) : null;
    final scope = finding.messageArgs['scope'];
    final api = finding.messageArgs['api'];
    // 被截断的点名数量（导出组件可达上百个，正文只列前若干个）。
    final more = finding.messageArgs['more'];
    // sharedUserId 的值（一条发现里只有一个 id）。
    final id = finding.messageArgs['id'];

    final String? localized = switch (code) {
      'ios.usage_description' =>
        key == null ? null : f.ios_usage_description(key: key),
      'ios.nested_usage_description' => (key == null || bundle == null)
          ? null
          : f.ios_nested_usage_description(bundle: bundle, key: key),
      'ios.photo_picker' => f.ios_photo_picker,
      'android.webview_bridge_unsafe' => f.android_webview_bridge_unsafe,
      'android.malware_indicators' => signals == null
          ? null
          : f.android_malware_indicators(
              signals: _joinNames(finding.messageArgs['signals'], t) ?? '—',
              reflection: finding.messageArgs['reflection'] == true
                  ? f.android_malware_reflection_suffix
                  : '',
            ),
      'ios.jailbreak_toolkit' => (() {
          final components = _joinNames(finding.messageArgs['components'], t);
          if (components == null) return null;
          return f.ios_jailbreak_toolkit(
            components: components,
            kernel: finding.messageArgs['kernelExploit'] == true
                ? f.ios_jailbreak_kernel_suffix
                : '',
          );
        })(),
      'ios.upload_api' => f.ios_upload_api,
      'ios.repackaged' => (() {
          final dylibs = _joinNames(finding.messageArgs['dylibs'], t);
          if (dylibs == null) return null;
          return f.ios_repackaged(dylibs: dylibs);
        })(),
      'baseline.mismatch' => (() {
          final packageId = finding.messageArgs['packageId'];
          final expected = finding.messageArgs['expected'];
          final actual = finding.messageArgs['actual'];
          if (packageId is! String ||
              expected is! String ||
              actual is! String) {
            return null;
          }
          return t.theft.baseline_mismatch_message(
            packageId: packageId,
            expected: expected,
            actual: actual,
          );
        })(),
      'split.cert_mismatch' => (() {
          final packageId = finding.messageArgs['packageId'];
          if (packageId is! String) return null;
          return t.theft.split_cert_mismatch_message(packageId: packageId);
        })(),
      'seal.mismatch' => (() {
          final path = finding.messageArgs['path'];
          final expected = finding.messageArgs['expected'];
          final actual = finding.messageArgs['actual'];
          if (path is! String || expected is! String || actual is! String) {
            return null;
          }
          return t.theft.seal_mismatch_message(
            path: path,
            expected: expected,
            actual: actual,
          );
        })(),
      'crypto.theft_risk' => signals == null
          ? null
          : '${f.crypto_theft_risk(
              signals: _joinNames(signals, t) ?? '—',
              // 没有地址时整句不出现 —— 印出「0 个地址」比不印更让人困惑。
              addresses: addressCount is int && addressCount > 0
                  ? f.crypto_theft_risk_addresses(count: addressCount)
                  : '',
            )}'
              // 「没看全」必须单独说一句：否则「没报出来」会被读成「没有」。
              '${blindSpots is List && blindSpots.isNotEmpty ? '\n\n${f.crypto_theft_risk_blind_spots}' : ''}',
      'android.packer' => names == null ? null : f.android_packer(names: names),
      'android.deeplink' => (count == null || schemes == null)
          ? null
          : f.android_deeplink(
              count: count,
              schemes: _joinNames(finding.messageArgs['schemes'], t) ?? '—',
              components: finding.messageArgs['components'] ?? '—',
            ),
      'android.cert_pinning' => (count == null || domains == null)
          ? null
          : f.android_cert_pinning(
              count: count,
              domains: _joinNames(finding.messageArgs['domains'], t) ?? '—',
            ),
      'android.provider_exposed' => (count == null || names == null)
          ? null
          : f.android_provider_exposed(count: count, names: names),
      'android.permission_not_grantable' =>
        name == null ? null : f.android_permission_not_grantable(name: name),
      'ios.entitlement_capability' => (name == null || capability == null)
          ? null
          : f.ios_entitlement_capability(name: name, capability: capability),
      'ios.ats_exception' => (count == null || weakened == null)
          ? null
          : f.ios_ats_exception(
              count: count,
              weakened: weakened,
              domains: _joinNames(finding.messageArgs['domains'], t) ?? '—',
            ),
      'ios.reference_tables' => (classes == null || selectors == null)
          ? null
          : f.ios_reference_tables(
              classes: classes,
              selectors: selectors,
            ),
      'ios.permission_request' => (count == null || apis == null)
          ? null
          : f.ios_permission_request(count: count, apis: apis),
      'ios.rule_a' => f.ios_rule_a,
      'ios.ocr_capability' => f.ios_ocr_capability,
      'ios.rule_c' => f.ios_rule_c,
      'ios.rule_f' => f.ios_rule_f,
      'ios.encrypted_binary' => (() {
          final count = finding.messageArgs['count'];
          final path = finding.messageArgs['path'];
          if (count == null || path is! String) return null;
          return f.ios_encrypted_binary(count: count, path: path);
        })(),
      // FairPlay 加密时的否定结论：密文里的内容没看见，不能说“未发现”。
      'ios.rule_f_encrypted' => (scannedBytes == null ||
              totalBytes == null ||
              percent == null ||
              encrypted == null)
          ? null
          : f.ios_rule_f_encrypted(
              encrypted: encrypted,
              scannedBytes: scannedBytes,
              totalBytes: totalBytes,
              percent: percent,
            ),
      // 截断时的否定结论（与 Android 的 `android.rule_f_truncated` 同构）。
      'ios.rule_f_truncated' => (scannedBytes == null ||
              totalBytes == null ||
              percent == null ||
              overBudget == null ||
              unread == null)
          ? null
          : f.ios_rule_f_truncated(
              scannedBytes: scannedBytes,
              totalBytes: totalBytes,
              percent: percent,
              overBudget: overBudget,
              unread: unread,
            ),
      'ios.url_schemes' => (count == null || schemes == null)
          ? null
          : f.ios_url_schemes(count: count, schemes: schemes),
      'ios.scan_coverage' => (total == null || scanned == null || bytes == null)
          ? null
          : f.ios_scan_coverage(total: total, scanned: scanned, bytes: bytes),
      'ios.scan_coverage_encrypted' =>
        (total == null || scanned == null || bytes == null || encrypted == null)
            ? null
            : f.ios_scan_coverage_encrypted(
                total: total,
                scanned: scanned,
                bytes: bytes,
                encrypted: encrypted,
              ),
      'ios.scan_coverage_gap' =>
        (total == null || scanned == null || bytes == null || uncovered == null)
            ? null
            : f.ios_scan_coverage_gap(
                total: total,
                scanned: scanned,
                bytes: bytes,
                uncovered: uncovered,
              ),
      // 中文话术只是线索，正文必须说清「不是判决」，命中原文在证据里。
      'android.unicode_phrase' =>
        count == null ? null : f.android_unicode_phrase(count: count),
      'android.resource_unicode_phrase' => count == null
          ? null
          : f.android_resource_unicode_phrase(
              count: count,
              strings: finding.messageArgs['strings'] ?? '—',
            ),
      'ios.unicode_phrase' =>
        count == null ? null : f.ios_unicode_phrase(count: count),
      'ios.strings_unicode_phrase' => count == null
          ? null
          : f.ios_strings_unicode_phrase(
              count: count,
              strings: finding.messageArgs['strings'] ?? '—',
            ),
      'ios.capability_no_usage' => (key == null || api == null)
          ? null
          : f.ios_capability_no_usage(key: key, api: api),
      'ios.usage_without_api' => (key == null || scope == null)
          ? null
          : f.ios_usage_without_api(key: key, scope: scope),
      'ios.photo_library' => f.ios_photo_library,
      'ios.photo_library_no_usage' => f.ios_photo_library_no_usage,
      'ios.camera' => f.ios_camera,
      'ios.camera_no_usage' => f.ios_camera_no_usage,
      'ios.rule_b' => sources == null ? null : f.ios_rule_b(sources: sources),
      'ios.rule_e' => (modes == null || sources == null)
          ? null
          : f.ios_rule_e(modes: modes, sources: sources),
      'ios.rule_d' => f.ios_rule_d,
      'ios.rule_d_escalated' => f.ios_rule_d_escalated,
      'ios.privacy_info' => f.ios_privacy_info,
      'ios.privacy_tracking' => f.ios_privacy_tracking,
      'android.permission_uncategorized' => (count == null || names == null)
          ? null
          : f.android_permission_uncategorized(count: count, names: names),
      'android.permission_sdk23_conditional' => name == null
          ? null
          : f.android_permission_sdk23_conditional(name: name),
      'android.rule_a' => names == null ? null : f.android_rule_a(names: names),
      'android.rule_d' => f.android_rule_d,
      'android.rule_d_escalated' => f.android_rule_d_escalated,
      'android.rule_e' => f.android_rule_e,
      'android.rule_f' => f.android_rule_f,
      // 截断时的否定结论：必须带上「扫了多少 / 一共多少」，否则这句话会被
      // 读成「这个应用不上传」。
      'android.rule_f_truncated' => (scannedBytes == null ||
              totalBytes == null ||
              percent == null ||
              skippedDex == null ||
              unanalysedDex == null)
          ? null
          : f.android_rule_f_truncated(
              scannedBytes: scannedBytes,
              totalBytes: totalBytes,
              percent: percent,
              skippedDex: skippedDex,
              unanalysedDex: unanalysedDex,
            ),
      'ios.native_symbols' => (count == null || symbols == null)
          ? null
          : f.ios_native_symbols(count: count, symbols: symbols),
      'android.native_symbols' => (count == null || symbols == null)
          ? null
          : f.android_native_symbols(count: count, symbols: symbols),
      'android.ocr_capability' =>
        parts == null ? null : f.android_ocr_capability(parts: parts),
      'android.upload_api' =>
        parts == null ? null : f.android_upload_api(parts: parts),
      'android.network_endpoints' =>
        parts == null ? null : f.android_network_endpoints(parts: parts),
      'android.network_client' =>
        parts == null ? null : f.android_network_client(parts: parts),
      'android.rule_b' => (inputClues == null || ocrClues == null)
          ? null
          : f.android_rule_b(inputClues: inputClues, ocrClues: ocrClues),
      'android.rule_c' => f.android_rule_c,
      'android.debuggable' => f.android_debuggable,
      'android.exported_component' => (count == null || names == null)
          ? null
          : f.android_exported_component(count: count, names: names),
      // 组件数超过点名上限时的措辞（真实包上可达 159 个，全列出来没人看）。
      'android.exported_component_many' =>
        (count == null || names == null || more == null)
            ? null
            : f.android_exported_component_many(
                count: count, names: names, more: more),
      'android.allow_backup' => f.android_allow_backup,
      'android.shared_user_id' =>
        id == null ? null : f.android_shared_user_id(id: id),
      'android.exported_component_weak' => (count == null || names == null)
          ? null
          : f.android_exported_component_weak(count: count, names: names),
      'android.exported_component_weak_many' =>
        (count == null || names == null || more == null)
            ? null
            : f.android_exported_component_weak_many(
                count: count, names: names, more: more),
      'android.third_party_sdk' => (count == null || names == null)
          ? null
          : f.android_third_party_sdk(count: count, names: names),
      'android.native_exec_stack' => (count == null || names == null)
          ? null
          : f.android_native_exec_stack(count: count, names: names),
      'android.native_exec_stack_many' =>
        (count == null || names == null || more == null)
            ? null
            : f.android_native_exec_stack_many(
                count: count, names: names, more: more),
      'android.v1_only_signing' => f.android_v1_only_signing,
      'android.unsigned' => f.android_unsigned,
      'android.webview_bridge' => f.android_webview_bridge,
      'android.permission_without_api' =>
        names == null ? null : f.android_permission_without_api(names: names),
      'ios.rule_g' => sources == null ? null : f.ios_rule_g(sources: sources),
      'ios.rule_g_common' =>
        sources == null ? null : f.ios_rule_g_common(sources: sources),
      'ios.get_task_allow' => f.ios_get_task_allow,
      'ios.push_sandbox' => f.ios_push_sandbox,
      'android.rule_g' =>
        sources == null ? null : f.android_rule_g(sources: sources),
      'android.special_access' =>
        sources == null ? null : f.android_special_access(sources: sources),
      'android.screen_capture' =>
        parts == null ? null : f.android_screen_capture(parts: parts),
      'android.permission_expired' => (name == null || note == null)
          ? null
          : f.android_permission_expired(name: name, note: note),
      'android.permission_inert' => (name == null || note == null)
          ? null
          : f.android_permission_inert(name: name, note: note),
      'android.permission_rule' => rule == null
          ? null
          : f.android_permission_rule(description: rule.description),
      'android.permission_rule_with_note' => (rule == null || note == null)
          ? null
          : f.android_permission_rule_with_note(
              description: rule.description,
              note: note,
            ),
      _ => null,
    };
    var text = localized ?? finding.finding;
    // WebView 的「同时观察到」与 provider 的几种补充说明都是**条件句**，
    // 塞进模板会变成一堆条件占位符；改成拼在正文后面，每种情况一句、各自本地化。
    if (code == 'android.webview_bridge' ||
        code == 'android.webview_bridge_unsafe') {
      text = _appendWebViewExtras(text, finding.messageArgs['extras'], t);
    } else if (code == 'android.provider_exposed') {
      text = _appendProviderSuffixes(text, finding, t);
    }
    return text;
  }

  /// WebView 开关的「同时观察到」句子。
  static String _appendWebViewExtras(
    String base,
    Object? extrasArg,
    Translations t,
  ) {
    if (extrasArg is! List || extrasArg.isEmpty) return base;
    final f = t.security.finding_texts;
    final labels = <String>[
      for (final id in extrasArg)
        switch ('$id') {
          'js-enabled' => f.android_webview_extra_js_enabled,
          'universal-file-access' =>
            f.android_webview_extra_universal_file_access,
          'file-url-access' => f.android_webview_extra_file_url_access,
          _ => '$id',
        },
    ];
    return '$base ${f.android_webview_extras(extras: labels.join(t.security.list_join))}';
  }

  /// provider 发现的补充句（省略数量 / URI 授权 / 单向保护 / 弱权限）。
  static String _appendProviderSuffixes(
    String base,
    SecurityFinding finding,
    Translations t,
  ) {
    final f = t.security.finding_texts;
    final more = finding.messageArgs['more'];
    final parts = <String>[
      base,
      if (more != null) f.android_provider_exposed_more(more: more),
      if (finding.messageArgs['grantUri'] == true)
        f.android_provider_exposed_grant_uri,
      if (finding.messageArgs['partial'] == true)
        f.android_provider_exposed_partial,
      if (finding.messageArgs['weak'] == true) f.android_provider_exposed_weak,
    ];
    return parts.join(' ');
  }

  /// 发现项**建议**的本地化正文，语义同 [findingText]。
  static String recommendationText(SecurityFinding finding, Translations t) {
    final code = finding.recommendationCode;
    if (code == null) return finding.recommendation;

    final f = t.security.finding_texts;
    final ruleName = finding.messageArgs['name'];
    final rule = ruleName is String ? _permissionRuleText(ruleName, t) : null;
    final String? localized = switch (code) {
      'ios.usage_description.cross_check' =>
        f.ios_usage_description_cross_check,
      'ios.photo_picker.confirm_input_path' =>
        f.ios_photo_picker_confirm_input_path,
      'ios.permission_request.review' => f.ios_permission_request_review,
      'ios.ats_exception.review' => f.ios_ats_exception_review,
      'ios.reference_tables.no_action' => f.ios_reference_tables_no_action,
      'android.permission_not_grantable.review' =>
        f.android_permission_not_grantable_review,
      'android.provider_exposed.review' => f.android_provider_exposed_review,
      'android.deeplink.review' => f.android_deeplink_review,
      'android.cert_pinning.review' => f.android_cert_pinning_review,
      'android.packer.review' => f.android_packer_review,
      'android.malware_indicators.review' =>
        f.android_malware_indicators_review,
      'crypto.theft_risk.review' => f.crypto_theft_risk_review,
      'seal.mismatch.review' => t.theft.seal_mismatch_review,
      'split.cert_mismatch.review' => t.theft.split_cert_mismatch_review,
      'baseline.mismatch.review' => t.theft.baseline_mismatch_review,
      'ios.entitlement_capability.review' =>
        f.ios_entitlement_capability_review,
      'ios.capability_no_usage.add_usage' =>
        f.ios_capability_no_usage_add_usage,
      'ios.usage_without_api.review' => f.ios_usage_without_api_review,
      'ios.jailbreak_toolkit.review' => f.ios_jailbreak_toolkit_review,
      'ios.repackaged.review' => f.ios_repackaged_review,
      'ios.upload_api.confirm_sink' => f.ios_upload_api_confirm_sink,
      'ios.rule_a.manual_review' => f.ios_rule_a_manual_review,
      'ios.ocr_capability.confirm_input_and_sink' =>
        f.ios_ocr_capability_confirm_input_and_sink,
      'ios.rule_c.manual_review' => f.ios_rule_c_manual_review,
      'ios.rule_f.runtime_traffic' => f.ios_rule_f_runtime_traffic,
      'ios.encrypted_binary.manual_review' =>
        f.ios_encrypted_binary_manual_review,
      'ios.url_schemes.manual_review' => f.ios_url_schemes_manual_review,
      'ios.scan_coverage.manual_review' => f.ios_scan_coverage_manual_review,
      'android.unicode_phrase.review' => f.android_unicode_phrase_review,
      'android.resource_unicode_phrase.review' =>
        f.android_resource_unicode_phrase_review,
      'ios.unicode_phrase.review' => f.ios_unicode_phrase_review,
      'ios.strings_unicode_phrase.review' =>
        f.ios_strings_unicode_phrase_review,
      'ios.photo_library.review' => f.ios_photo_library_review,
      'ios.photo_library_no_usage.add_usage' =>
        f.ios_photo_library_no_usage_add_usage,
      'ios.camera.check_purpose' => f.ios_camera_check_purpose,
      'ios.camera_no_usage.add_usage' => f.ios_camera_no_usage_add_usage,
      'ios.rule_b.confirm_pipeline' => f.ios_rule_b_confirm_pipeline,
      'ios.rule_e.manual_review' => f.ios_rule_e_manual_review,
      'ios.rule_d.manual_review' => f.ios_rule_d_manual_review,
      'ios.privacy_info.cross_check' => f.ios_privacy_info_cross_check,
      'ios.privacy_tracking.confirm_att' => f.ios_privacy_tracking_confirm_att,
      'android.permission_uncategorized.manual_review' =>
        f.android_permission_uncategorized_manual_review,
      'android.permission_sdk23_conditional.verify' =>
        f.android_permission_sdk23_conditional_verify,
      'android.debuggable.remove' => f.android_debuggable_remove,
      'android.exported_component.review' =>
        f.android_exported_component_review,
      'android.shared_user_id.review' => f.android_shared_user_id_review,
      'android.third_party_sdk.review' => f.android_third_party_sdk_review,
      'android.native_exec_stack.review' => f.android_native_exec_stack_review,
      'android.v1_only_signing.review' => f.android_v1_only_signing_review,
      'android.unsigned.review' => f.android_unsigned_review,
      'android.webview_bridge.review' => f.android_webview_bridge_review,
      'android.permission_without_api.review' =>
        f.android_permission_without_api_review,
      'ios.rule_g.manual_review' => f.ios_rule_g_manual_review,
      'ios.get_task_allow.review' => f.ios_get_task_allow_review,
      'ios.push_sandbox.review' => f.ios_push_sandbox_review,
      'android.allow_backup.review' => f.android_allow_backup_review,
      'android.rule_g.manual_review' => f.android_rule_g_manual_review,
      'android.special_access.review' => f.android_special_access_review,
      'android.screen_capture.review' => f.android_screen_capture_review,
      'android.rule_a.manual_review' => f.android_rule_a_manual_review,
      'android.rule_d.manual_review' => f.android_rule_d_manual_review,
      'android.rule_e.manual_review' => f.android_rule_e_manual_review,
      'android.rule_f.runtime_traffic' => f.android_rule_f_runtime_traffic,
      'android.ocr_capability.check_pipeline' =>
        f.android_ocr_capability_check_pipeline,
      'android.upload_api.manual_review' => f.android_upload_api_manual_review,
      'android.network_endpoints.verify' => f.android_network_endpoints_verify,
      'android.network_client.manual_review' =>
        f.android_network_client_manual_review,
      'android.rule_b.confirm_pipeline' => f.android_rule_b_confirm_pipeline,
      'android.rule_c.manual_review' => f.android_rule_c_manual_review,
      'android.permission_expired.keep_observing' =>
        f.android_permission_expired_keep_observing,
      'android.permission_inert.check_legacy' =>
        f.android_permission_inert_check_legacy,
      'android.permission_rule.risk_note' => rule == null
          ? null
          : f.android_permission_rule_risk_note(riskNote: rule.riskNote),
      // 原生符号的「建议」与「关联说明」「局限」是一组。此前三条都产出了 code
      // 却没有分支 —— 编译通过、中文界面静默显示英文（审计 P2-7）。
      'ios.native_symbols.manual_review' => f.ios_native_symbols_manual_review,
      'android.native_symbols.manual_review' =>
        f.android_native_symbols_manual_review,
      _ => null,
    };
    final text = localized ?? finding.recommendation;
    return text;
  }

  /// 「疑似」级发现的**验证路径**：静态分析只能看到线索同现，怎么在运行时确认。
  ///
  /// 只对 `SecurityConfidence.suspected` 返回非空 —— `confirmed` 是已证实的
  /// 事实，`independentCapability` 只陈述能力，都不需要「怎么验」。
  ///
  /// 按 `ruleId` 分组给出**可执行**的步骤（抓包 / 日志 / Frida / 反编译核对）；
  /// 没有专门分组的 suspected 规则按平台给通用步骤 —— 不编造具体到命令的
  /// 假精确。此前所有 suspected 发现共用一句通用提示（`verify_suspected_hint`），
  /// 用户仍然不知道「怎么核」；这里把验证手段与规则语义对上。
  static String? verificationText(SecurityFinding finding, Translations t) {
    if (finding.confidence != SecurityConfidence.suspected) return null;
    final v = t.security.verify;
    return switch (finding.ruleId) {
      'ANDROID-RULE-A' ||
      'ANDROID-RULE-B' ||
      'ANDROID-RULE-C' ||
      'ANDROID-RULE-E' ||
      'ANDROID-RULE-G' =>
        v.android_exfil,
      'IOS-RULE-B' ||
      'IOS-RULE-C' ||
      'IOS-RULE-E' ||
      'IOS-RULE-G' ||
      'IOS-RULE-G-COMMON' =>
        v.ios_exfil,
      // 相册 / 相机 / 用途说明：验证的是**权限流程**，不是数据外发。
      'IOS-RULE-A' ||
      'IOS-PHOTO-PICKER' ||
      'IOS-PHOTO-LIBRARY' ||
      'IOS-PHOTO-LIBRARY-NO-USAGE' ||
      'IOS-CAMERA' ||
      'IOS-CAMERA-NO-USAGE' ||
      'IOS-USAGE-MISSING-FOR-API' =>
        v.ios_permission,
      'ANDROID-PERMISSION-WITHOUT-API' => v.android_permission,
      'ANDROID-PACKER' => v.android_packer,
      'ANDROID-WEBVIEW-BRIDGE' => v.android_webview,
      _ => finding.platform == SecurityPlatform.android
          ? v.android_generic
          : v.ios_generic,
    };
  }

  /// 发现项**关联说明**的本地化正文，语义同 [findingText]。
  ///
  /// 返回 `null` 表示这条发现项没有关联说明（或没填 code 时原文为空）。
  static String? relationshipText(SecurityFinding finding, Translations t) {
    final raw = finding.relationship;
    final code = finding.relationshipCode;
    if (code == null) return raw;

    final f = t.security.finding_texts;
    // 规则 C 的关联说明要嵌「出现在哪个方法体里」—— 这是目前唯一带参数的
    // 关联说明，因此 relationshipArgs 是**有真实消费者才加**的。
    final caller = finding.relationshipArgs['caller'];
    final path = finding.relationshipArgs['path'];
    final hops = finding.relationshipArgs['hops'];
    final String? localized = switch (code) {
      'ios.usage_without_api.relationship' =>
        f.ios_usage_without_api_relationship,
      'ios.rule_a.relationship' => f.ios_rule_a_relationship,
      'ios.rule_b.relationship' => f.ios_rule_b_relationship,
      'ios.rule_c.relationship' => f.ios_rule_c_relationship,
      'ios.rule_e.relationship' => f.ios_rule_e_relationship,
      'android.rule_g.relationship' => f.android_rule_g_relationship,
      'android.rule_e.relationship' => f.android_rule_e_relationship,
      'android.ocr_capability.relationship_code_refs' =>
        f.android_ocr_capability_relationship_code_refs,
      'android.ocr_capability.relationship_strings_only' =>
        f.android_ocr_capability_relationship_strings_only,
      'android.upload_api.relationship_code_refs' =>
        f.android_upload_api_relationship_code_refs,
      'android.upload_api.relationship_strings_only' =>
        f.android_upload_api_relationship_strings_only,
      'android.network_client.relationship_code_refs' =>
        f.android_network_client_relationship_code_refs,
      'android.network_client.relationship_strings_only' =>
        f.android_network_client_relationship_strings_only,
      'android.rule_b.relationship' => f.android_rule_b_relationship,
      'android.rule_c.relationship_package' =>
        f.android_rule_c_relationship_package,
      'android.rule_c.relationship_method' => caller == null
          ? null
          : f.android_rule_c_relationship_method(caller: caller),
      'android.rule_c.relationship_chain' => (path == null || hops == null)
          ? null
          : f.android_rule_c_relationship_chain(path: path, hops: hops),
      'ios.native_symbols.relationship' => f.ios_native_symbols_relationship,
      'android.native_symbols.relationship' =>
        f.android_native_symbols_relationship,
      _ => null,
    };
    return localized ?? raw;
  }

  /// 发现项**检测局限**的本地化正文，语义同 [findingText]。
  static String? limitationText(SecurityFinding finding, Translations t) {
    final raw = finding.limitation;
    final code = finding.limitationCode;
    // 调用链局限里的跳数（由引擎写在 `limitationArgs` 里）。
    final hops = finding.limitationArgs['hops'];
    if (code == null) return raw;

    final f = t.security.finding_texts;
    final targetSdk = finding.limitationArgs['targetSdk'];
    final String? localized = switch (code) {
      'seal.mismatch.limitation' => t.theft.seal_mismatch_limitation,
      'split.cert_mismatch.limitation' =>
        t.theft.split_cert_mismatch_limitation,
      'baseline.mismatch.limitation' => t.theft.baseline_mismatch_limitation,
      'ios.url_schemes.limitation' => f.ios_url_schemes_limitation,
      'ios.scan_coverage.limitation' => f.ios_scan_coverage_limitation,
      'android.unicode_phrase.limitation' =>
        f.android_unicode_phrase_limitation,
      'android.resource_unicode_phrase.limitation' =>
        f.android_resource_unicode_phrase_limitation,
      'ios.unicode_phrase.limitation' => f.ios_unicode_phrase_limitation,
      'ios.strings_unicode_phrase.limitation' =>
        f.ios_strings_unicode_phrase_limitation,
      'ios.capability_no_usage.limitation' =>
        f.ios_capability_no_usage_limitation,
      'ios.usage_without_api.limitation' => f.ios_usage_without_api_limitation,
      'ios.photo_library.limitation' => f.ios_photo_library_limitation,
      'ios.rule_a.limitation' => f.ios_rule_a_limitation,
      'ios.rule_b.limitation' => f.ios_rule_b_limitation,
      'ios.rule_c.limitation' => f.ios_rule_c_limitation,
      'ios.rule_d.limitation' => f.ios_rule_d_limitation,
      'ios.rule_e.limitation' => f.ios_rule_e_limitation,
      'ios.privacy_info.limitation' => f.ios_privacy_info_limitation,
      'ios.rule_f.limitation' => f.ios_rule_f_limitation,
      'ios.rule_f.limitation_incomplete' => f.ios_rule_f_limitation_incomplete,
      'ios.rule_f.limitation_encrypted' => f.ios_rule_f_limitation_encrypted,
      'ios.encrypted_binary.limitation' => f.ios_encrypted_binary_limitation,
      'android.permission_sdk23_conditional.limitation' =>
        f.android_permission_sdk23_conditional_limitation,
      'android.debuggable.limitation' => f.android_debuggable_limitation,
      'android.shared_user_id.limitation' =>
        f.android_shared_user_id_limitation,
      'android.third_party_sdk.limitation' =>
        f.android_third_party_sdk_limitation,
      'android.native_exec_stack.limitation' =>
        f.android_native_exec_stack_limitation,
      'android.v1_only_signing.limitation' =>
        f.android_v1_only_signing_limitation,
      'android.unsigned.limitation' => f.android_unsigned_limitation,
      'android.webview_bridge.limitation' =>
        f.android_webview_bridge_limitation,
      'android.permission_without_api.limitation' =>
        f.android_permission_without_api_limitation,
      'ios.rule_g.limitation' => f.ios_rule_g_limitation,
      'ios.get_task_allow.limitation' => f.ios_get_task_allow_limitation,
      'ios.push_sandbox.limitation' => f.ios_push_sandbox_limitation,
      'android.exported_component.limitation' =>
        f.android_exported_component_limitation,
      'android.allow_backup.limitation' => f.android_allow_backup_limitation,
      'android.rule_g.limitation' => f.android_rule_g_limitation,
      'android.special_access.limitation' =>
        f.android_special_access_limitation,
      'android.rule_a.limitation' => f.android_rule_a_limitation,
      'android.rule_d.limitation' => f.android_rule_d_limitation,
      'android.rule_e.limitation' => f.android_rule_e_limitation,
      'android.rule_f.limitation_no_dex' => f.android_rule_f_limitation_no_dex,
      'android.rule_f.limitation_scope' => f.android_rule_f_limitation_scope,
      'android.rule_f.limitation_incomplete' =>
        f.android_rule_f_limitation_incomplete,
      'android.ocr_capability.limitation' =>
        f.android_ocr_capability_limitation,
      'android.network_endpoints.limitation' =>
        f.android_network_endpoints_limitation,
      'android.network_client.limitation' =>
        f.android_network_client_limitation,
      'android.rule_b.limitation' => f.android_rule_b_limitation,
      'android.rule_c.limitation' => f.android_rule_c_limitation,
      'android.permission_expired.limitation' => targetSdk == null
          ? null
          : f.android_permission_expired_limitation(targetSdk: targetSdk),
      'android.permission_rule.limitation' =>
        f.android_permission_rule_limitation,
      'ios.native_symbols.limitation' => f.ios_native_symbols_limitation,
      'android.native_symbols.limitation' =>
        f.android_native_symbols_limitation,
      'android.screen_capture.limitation' =>
        f.android_screen_capture_limitation,
      'android.provider_exposed.limitation' =>
        f.android_provider_exposed_limitation,
      // 找到调用链之后的局限说明：不能再写「不是调用图分析」。
      'android.rule_c.limitation_graph' =>
        hops == null ? null : f.android_rule_c_limitation_graph(hops: hops),
      'android.rule_c.limitation_graph_truncated' => hops == null
          ? null
          : f.android_rule_c_limitation_graph_truncated(hops: hops),
      'android.deeplink.limitation' => f.android_deeplink_limitation,
      'ios.reference_tables.limitation' => f.ios_reference_tables_limitation,
      'ios.jailbreak_toolkit.limitation' => f.ios_jailbreak_toolkit_limitation,
      'ios.repackaged.limitation' => f.ios_repackaged_limitation,
      'android.malware_indicators.limitation' =>
        f.android_malware_indicators_limitation,
      'crypto.theft_risk.limitation' => f.crypto_theft_risk_limitation,
      _ => null,
    };
    return localized ?? raw;
  }

  /// 一个原生符号的**本地化说明**，形如 `执行 shell 命令（system）`。
  ///
  /// 表（`nativeSymbolMarkers`）里存的是「类别 id + 英文回退」，符号名单独拼 ——
  /// 26 条记录只对应 14 类说明，逐个写会把同一句话抄十几遍，改一处措辞就会
  /// 漏掉另外几处。
  ///
  /// 认不出的符号名原样返回：**宁可显示裸符号，也不要显示空白**。
  static String nativeSymbolText(String symbol, Translations t) {
    final marker = nativeSymbolMarkerIndex[symbol];
    if (marker == null) return symbol;

    final n = t.security.native_symbols;
    final String? label = switch (marker.descriptionCode) {
      'shell' => n.shell,
      'shell_popen' => n.shell_popen,
      'exec_image' => n.exec_image,
      'fork' => n.fork,
      'dlopen' => n.dlopen,
      'dlsym' => n.dlsym,
      'dladdr' => n.dladdr,
      'ptrace' => n.ptrace,
      'socket' => n.socket,
      'connect' => n.connect,
      'send' => n.send,
      'recv' => n.recv,
      'resolve' => n.resolve,
      'system_property' => n.system_property,
      _ => null,
    };
    if (label == null) return marker.description;
    return n.line(text: label, symbol: symbol);
  }

  /// 把一串原生符号名组装成**本地化**的一句话片段。
  static String? _nativeSymbolsText(Object? arg, Translations t) {
    if (arg is! List) return null;
    final symbols = arg.whereType<String>().toList();
    if (symbols.isEmpty) return null;
    return symbols
        .map((symbol) => nativeSymbolText(symbol, t))
        .join(t.security.list_join);
  }

  /// DEX 类型描述符 → 人类可读形式（阶段 4.3）。
  ///
  /// - `Lcom/foo/Bar;` → `com.foo.Bar`
  /// - `[Ljava/lang/String;` → `java.lang.String[]`
  /// - `+0x10` → `+16`（偏移是**字节**，十六进制只是 DEX 里的写法）
  ///
  /// **只改呈现**：引擎数据与 JSON 保留原始描述符 —— 那是能逐字对上
  /// `dexdump -d` 输出的形式，改了就再也无法和工具输出核对。
  /// 与「JSON 保留机器 id、UI 显示本地化名字」是同一条原则。
  static final RegExp _typeDescriptor = RegExp(r'(\[*)L([A-Za-z0-9_/$]+);');
  static final RegExp _hexOffset = RegExp(r'\+0x([0-9a-fA-F]+)');

  static String readableEvidenceText(String text) {
    final withoutDescriptors = text.replaceAllMapped(_typeDescriptor, (m) {
      final arraySuffix = '[]' * m.group(1)!.length;
      return '${m.group(2)!.replaceAll('/', '.')}$arraySuffix';
    });
    return withoutDescriptors.replaceAllMapped(
      _hexOffset,
      (m) => '+${int.parse(m.group(1)!, radix: 16)}',
    );
  }

  /// 证据详情的**本地化正文**，语义同 [findingText]。
  ///
  /// 详情里的标签（「引用」「调用点」「导入」）也是给人读的，此前由引擎直接
  /// 写成中文括号 —— 英文界面里就出现 `（引用）`。没填 `detailCode` 的条目
  /// 继续按原文渲染。
  static String detailText(SecurityEvidence evidence, Translations t) {
    final code = evidence.detailCode;
    if (code == null) return evidence.detail;

    final e = t.security.evidence_texts;
    final marker = evidence.detailArgs['marker'];
    final samples = evidence.detailArgs['samples'];
    final symbol = evidence.detailArgs['symbol'];
    final rawNames = evidence.detailArgs['rawNames'];
    final dex = evidence.detailArgs['dex'];
    final callSites = evidence.detailArgs['callSites'];
    // 规则 F 的证据要回答「扫了多少字节」，而不只是「扫了几个 DEX」。
    final scannedBytes = evidence.detailArgs['scannedBytes'];
    final totalBytes = evidence.detailArgs['totalBytes'];
    final percent = evidence.detailArgs['percent'];
    // iOS 规则 F 的证据还带「几个可执行文件 / 其中几个嵌套」。
    final executables = evidence.detailArgs['executables'];
    final nested = evidence.detailArgs['nested'];

    final String? localized = switch (code) {
      'code.reference' => (marker == null || samples == null)
          ? null
          : e.code_reference(marker: marker, samples: samples),
      'rule_f.scope' => (dex == null ||
              callSites == null ||
              scannedBytes == null ||
              totalBytes == null ||
              percent == null)
          ? null
          : e.android_rule_f_scope(
              dex: dex,
              callSites: callSites,
              scannedBytes: scannedBytes,
              totalBytes: totalBytes,
              percent: percent,
            ),
      'ios.rule_f.scope' => (executables == null ||
              nested == null ||
              scannedBytes == null ||
              totalBytes == null ||
              percent == null)
          ? null
          : e.ios_rule_f_scope(
              executables: executables,
              nested: nested,
              scannedBytes: scannedBytes,
              totalBytes: totalBytes,
              percent: percent,
            ),
      'permission.declared_without_api' => e.permission_declared_without_api,
      'code.call_site' => (marker == null || samples == null)
          ? null
          : e.code_call_site(marker: marker, samples: samples),
      'native_symbol.imported' => symbol == null
          ? null
          : e.native_symbol_imported(
              symbol: symbol,
              description: nativeSymbolText('$symbol', t),
            ),
      'native_symbol.imported_raw' => (symbol == null || rawNames == null)
          ? null
          : e.native_symbol_imported_raw(
              symbol: symbol,
              description: nativeSymbolText('$symbol', t),
              rawNames: rawNames,
            ),
      _ => null,
    };
    return readableEvidenceText(localized ?? evidence.detail);
  }

  /// 证据**位置**的本地化正文。
  ///
  /// 绝大多数位置是机器可读的事实（清单路径、`Info.plist` 键），不需要本地化；
  /// 少数是给人读的描述（「N 个 DEX 的字符串」）—— 那些带 `locationCode`。
  static String locationText(SecurityEvidence evidence, Translations t) {
    final code = evidence.locationCode;
    if (code == null) return evidence.location;

    final count = evidence.locationArgs['count'];
    final String? localized = switch (code) {
      'dex.strings' => count == null
          ? null
          : t.security.evidence_texts.dex_strings_location(count: count),
      _ => null,
    };
    return readableEvidenceText(localized ?? evidence.location);
  }

  /// 证据来源的**呈现层文案**。
  ///
  /// 引擎、JSON 与模型保留枚举名（`manifest` / `dexString` …）作为稳定 id；
  /// 界面、Markdown、HTML 这类给人读的出口必须换成文案 —— 否则中文报告里
  /// 会直接印出 `dexString`、`machoSymbol` 这样的机器名。认不出的原样返回。
  static String evidenceSourceLabel(Object? source, Translations t) {
    final s = t.security.evidence_sources;
    return switch ('${source ?? ''}') {
      'manifest' => s.manifest,
      'networkSecurityConfig' => s.network_security_config,
      'infoPlist' => s.info_plist,
      'privacyInfo' => s.privacy_info,
      'dexString' => s.dex_string,
      'dexMethodReference' => s.dex_method_reference,
      'machoSymbol' => s.macho_symbol,
      'nativeSymbol' => s.native_symbol,
      'nativeString' => s.native_string,
      'zipEntry' => s.zip_entry,
      'provisioning' => s.provisioning,
      'runtime' => s.runtime,
      'artifactEntry' => s.artifact_entry,
      'loadGraph' => s.load_graph,
      'sealDigest' => s.seal_digest,
      'iocDatabase' => s.ioc_database,
      'officialBaseline' => s.official_baseline,
      'other' => s.other,
      final other => other,
    };
  }

  /// 网络线索类型的呈现层文案（`domain` / `ipv4` / `ipv6` / `url` / `websocket`）。
  static String networkClueTypeLabel(Object? type, Translations t) {
    final n = t.security.network_clue_types;
    return switch ('${type ?? ''}') {
      'domain' => n.domain,
      'ipv4' => n.ipv4,
      'ipv6' => n.ipv6,
      'url' => n.url,
      'websocket' => n.websocket,
      final other => other,
    };
  }

  /// 去混淆候选**解码方式**的呈现层文案。
  ///
  /// 与 [networkClueTypeLabel] 分开：解码方式属于推导过程，类型属于结果。
  static String networkDecodeEncodingLabel(Object? encoding, Translations t) {
    final n = t.security.network_decode_encodings;
    return switch ('${encoding ?? ''}') {
      'base64' => n.base64,
      'base64Url' => n.base64_url,
      'hex' => n.hex,
      'reversed' => n.reversed,
      final other => other,
    };
  }

  /// 组装「代码引用 / 字符串提及 / 域名 / IP」这类**证据来源分项**。
  ///
  /// 引擎此前把标签和名字一起拼成一句中文（`'代码引用 A、B'`），再把分项用
  /// 中文分号连起来 —— 英文界面里就出现中文标签和中文标点。现在只传**名字列表**
  /// （它们本来就是终值：权限短名、标记说明都是英文），标签与两个分隔符都取自
  /// 语言包。
  static String? _evidencePartsText(Object? arg, Translations t) {
    if (arg is! Map) return null;
    final p = t.security.parts;
    final parts = <String>[];

    final codeRefs = _joinNames(arg['codeRefs'], t);
    if (codeRefs != null) parts.add(p.code_refs(names: codeRefs));

    final stringClues = _joinNames(arg['stringClues'], t);
    if (stringClues != null) parts.add(p.string_clues(names: stringClues));

    final domains = _joinNames(arg['domains'], t);
    if (domains != null) {
      parts.add(p.domains(count: arg['domainCount'] ?? 0, names: domains));
    }

    final ips = _joinNames(arg['ips'], t);
    if (ips != null) {
      parts.add(p.ips(count: arg['ipCount'] ?? 0, names: ips));
    }

    if (parts.isEmpty) return null;
    return parts.join(p.join);
  }

  /// 版本条件说明（`_Verdict.note`）的本地化文本。
  ///
  /// 它是**嵌在发现项正文里的一句话**（`"{name}: {note}"`），因此不能只做一层
  /// 查表：`messageArgs` 里带的是 `noteCode` + `noteArgs`，先在这里解析成一句
  /// 本地化的话，再作为参数交给外层文案。
  ///
  /// 认不出来就返回 `null`，外层据此整条回退到英文原文 ——
  /// 绝不渲染出 `{note}` 或半句话。
  static String? _verdictNoteText(
    Object? code,
    Object? args,
    Translations t,
  ) {
    if (code is! String) return null;
    final a = args is Map ? args : const {};
    final v = t.security.verdicts;
    final max = a['max'];
    final targetSdk = a['targetSdk'];
    final next = a['next'];
    final minApi = a['minApi'];
    final maxApi = a['maxApi'];

    return switch (code) {
      'max_sdk' => (max == null || targetSdk == null || next == null)
          ? null
          : v.max_sdk(max: max, targetSdk: targetSdk, next: next),
      'min_api' => (minApi == null || targetSdk == null)
          ? null
          : v.min_api(minApi: minApi, targetSdk: targetSdk),
      'max_api_effective_above' => (targetSdk == null || maxApi == null)
          ? null
          : v.max_api_effective_above(targetSdk: targetSdk, maxApi: maxApi),
      _ => null,
    };
  }

  /// 权限目录里一条规则的**本地化文本**（说明 + 风险说明）。
  ///
  /// 表里（`PermissionCatalog.rules`）存的是**英文回退**，本地化文案按
  /// 权限短名取 —— **短名本身就是这张表的稳定 id**，因此不需要额外的 code 字段。
  ///
  /// 24 个分支看着笨，但比「把两张表按索引对齐」安全：加权限时编译器会提醒
  /// 这个 switch 少了分支（Dart 的穷尽性检查管不到字符串，但
  /// `test/security_integration_test.dart` 里有一条「每个目录条目都有文案」
  /// 的测试兜着）。
  ///
  /// 认不出返回 `null`，调用方据此回退到英文原文。
  static ({String description, String riskNote})? _permissionRuleText(
    String name,
    Translations t,
  ) {
    final p = t.security.permission_rules;
    return switch (name) {
      'READ_MEDIA_IMAGES' => (
          description: p.read_media_images_description,
          riskNote: p.read_media_images_risk_note,
        ),
      'READ_MEDIA_VIDEO' => (
          description: p.read_media_video_description,
          riskNote: p.read_media_video_risk_note,
        ),
      'READ_MEDIA_AUDIO' => (
          description: p.read_media_audio_description,
          riskNote: p.read_media_audio_risk_note,
        ),
      'READ_MEDIA_VISUAL_USER_SELECTED' => (
          description: p.read_media_visual_user_selected_description,
          riskNote: p.read_media_visual_user_selected_risk_note,
        ),
      'READ_EXTERNAL_STORAGE' => (
          description: p.read_external_storage_description,
          riskNote: p.read_external_storage_risk_note,
        ),
      'WRITE_EXTERNAL_STORAGE' => (
          description: p.write_external_storage_description,
          riskNote: p.write_external_storage_risk_note,
        ),
      'MANAGE_EXTERNAL_STORAGE' => (
          description: p.manage_external_storage_description,
          riskNote: p.manage_external_storage_risk_note,
        ),
      'CAMERA' => (
          description: p.camera_description,
          riskNote: p.camera_risk_note,
        ),
      'INTERNET' => (
          description: p.internet_description,
          riskNote: p.internet_risk_note,
        ),
      'ACCESS_NETWORK_STATE' => (
          description: p.access_network_state_description,
          riskNote: p.access_network_state_risk_note,
        ),
      'ACCESS_WIFI_STATE' => (
          description: p.access_wifi_state_description,
          riskNote: p.access_wifi_state_risk_note,
        ),
      'CHANGE_WIFI_STATE' => (
          description: p.change_wifi_state_description,
          riskNote: p.change_wifi_state_risk_note,
        ),
      'FOREGROUND_SERVICE' => (
          description: p.foreground_service_description,
          riskNote: p.foreground_service_risk_note,
        ),
      'FOREGROUND_SERVICE_DATA_SYNC' => (
          description: p.foreground_service_data_sync_description,
          riskNote: p.foreground_service_data_sync_risk_note,
        ),
      'RECEIVE_BOOT_COMPLETED' => (
          description: p.receive_boot_completed_description,
          riskNote: p.receive_boot_completed_risk_note,
        ),
      'WAKE_LOCK' => (
          description: p.wake_lock_description,
          riskNote: p.wake_lock_risk_note,
        ),
      'REQUEST_IGNORE_BATTERY_OPTIMIZATIONS' => (
          description: p.request_ignore_battery_optimizations_description,
          riskNote: p.request_ignore_battery_optimizations_risk_note,
        ),
      'SCHEDULE_EXACT_ALARM' => (
          description: p.schedule_exact_alarm_description,
          riskNote: p.schedule_exact_alarm_risk_note,
        ),
      'QUERY_ALL_PACKAGES' => (
          description: p.query_all_packages_description,
          riskNote: p.query_all_packages_risk_note,
        ),
      'READ_PHONE_STATE' => (
          description: p.read_phone_state_description,
          riskNote: p.read_phone_state_risk_note,
        ),
      'ACCESS_FINE_LOCATION' => (
          description: p.access_fine_location_description,
          riskNote: p.access_fine_location_risk_note,
        ),
      'ACCESS_COARSE_LOCATION' => (
          description: p.access_coarse_location_description,
          riskNote: p.access_coarse_location_risk_note,
        ),
      'READ_CONTACTS' => (
          description: p.read_contacts_description,
          riskNote: p.read_contacts_risk_note,
        ),
      'READ_PRIVILEGED_PHONE_STATE' => (
          description: p.read_privileged_phone_state_description,
          riskNote: p.read_privileged_phone_state_risk_note,
        ),
      'READ_CLIPBOARD' => (
          description: p.read_clipboard_description,
          riskNote: p.read_clipboard_risk_note,
        ),
      'SYSTEM_ALERT_WINDOW' => (
          description: p.system_alert_window_description,
          riskNote: p.system_alert_window_risk_note,
        ),
      'REQUEST_INSTALL_PACKAGES' => (
          description: p.request_install_packages_description,
          riskNote: p.request_install_packages_risk_note,
        ),
      'ACCESS_BACKGROUND_LOCATION' => (
          description: p.access_background_location_description,
          riskNote: p.access_background_location_risk_note,
        ),
      'RECORD_AUDIO' => (
          description: p.record_audio_description,
          riskNote: p.record_audio_risk_note,
        ),
      'READ_SMS' => (
          description: p.read_sms_description,
          riskNote: p.read_sms_risk_note,
        ),
      'READ_CALL_LOG' => (
          description: p.read_call_log_description,
          riskNote: p.read_call_log_risk_note,
        ),
      'READ_CALENDAR' => (
          description: p.read_calendar_description,
          riskNote: p.read_calendar_risk_note,
        ),
      'POST_NOTIFICATIONS' => (
          description: p.post_notifications_description,
          riskNote: p.post_notifications_risk_note,
        ),
      _ => null,
    };
  }

  /// **结果级局限**的本地化文本。
  ///
  /// 与 [coverageNote] 同构：引擎产出 `AnalysisNote`（稳定 code + 英文回退 +
  /// 参数），这里按 code 取本地化文案，**认不出来就回退英文** ——
  /// 宁可显示英文，也不要显示空白或未替换的 `{count}`。
  ///
  /// 与 [limitationText] 的分工：那个是**单条发现项**的局限（挂在
  /// `SecurityFinding` 上），这个是**整个结果**的覆盖不足说明（挂在
  /// `SecurityAnalysisResult` 上）。
  static String limitationNoteText(AnalysisNote note, Translations t) {
    final n = t.security.limitation_notes;
    final a = note.args;
    final reason = a['reason'];
    final count = a['count'];
    // 总数（原生库加固那条说明要用「N 个里 M 个」的措辞）。
    final total = a['total'];
    // SDK 盘点：截断 / 读不出的 DEX 数。
    final truncated = a['truncated'];
    final failed = a['failed'];
    final path = a['path'];
    final bytes = a['bytes'];
    final limit = a['limit'];
    final names = _joinNames(a['names'], t);
    final name = a['name'];
    final dexCount = a['dexCount'];
    final codeValue = a['code'];
    final message = a['message'];
    final limitMiB = a['limitMiB'];
    final anomaly = a['anomaly'];
    // DEX 扫描预算的三个数（V2.4.9）：只给 `{name}` 时界面只能写「该文件只
    // 扫描了部分内容」，说不出「扫了多少 / 一共多大 / 覆盖几成」。
    final scannedBytes = a['scannedBytes'];
    final totalBytes = a['totalBytes'];
    final percent = a['percent'];
    // 加固/清单结构异常的参数（V2.4.11：这些说明改成 code + 参数，
    // 否则中文界面上是「容器/解析异常可能影响覆盖完整性：21 elements
    // declare a non-standard attributeStart…」这种半中半英）。
    final samples = a['samples'];
    final largest = a['largest'];
    final element = a['element'];
    final standard = a['standard'];
    final chunks = a['chunks'];
    final header = a['header'];
    final size = a['size'];
    // 字符串池实际偏移（标准 AXML 为 8；加固包会被诱饵 chunk 推后）。
    final offset = a['offset'];
    // AAB 资源表的失败原因（清单字段仍可信，只是资源引用没落点）。
    final aabFailure = a['failure'];

    final String? localized = switch (note.code) {
      'ios.url_schemes.unreadable' =>
        reason == null ? null : n.ios_url_schemes_unreadable(reason: reason),
      'ios.nested_plist.missing' =>
        count == null ? null : n.ios_nested_plist_missing(count: count),
      'ios.executable.over_budget' =>
        (path == null || bytes == null || limit == null)
            ? null
            : n.ios_executable_over_budget(
                path: path, bytes: bytes, limit: limit),
      'ios.executable.none_readable' => n.ios_executable_none_readable,
      'ios.executable.unscanned' => (count == null || names == null)
          ? null
          : n.ios_executable_unscanned(count: count, names: names),
      'ios.executables.truncated' => (count == null || total == null)
          ? null
          : n.ios_executables_truncated(count: count, total: total),
      'ios.macho.scan_summary' =>
        bytes == null ? null : n.ios_macho_scan_summary(bytes: bytes),
      'ios.privacy_info.unparsable' =>
        reason == null ? null : n.ios_privacy_info_unparsable(reason: reason),
      'ios.privacy_info.absent' => n.ios_privacy_info_absent,
      'ios.offline_static_analysis' => n.ios_offline_static_analysis,
      'ios.scan.truncated' => n.ios_scan_truncated,
      'ios.native_symbols.unreadable' => (count == null || names == null)
          ? null
          : n.ios_native_symbols_unreadable(count: count, names: names),
      'ios.native_symbols.stripped' => n.ios_native_symbols_stripped,
      'ios.native_symbols.semantics' => n.ios_native_symbols_semantics,
      'ios.permission_request.no_methname' =>
        n.ios_permission_request_no_methname,
      'ios.reference_tables.unsupported' => reason == null
          ? null
          : n.ios_reference_tables_unsupported(reason: reason),
      'android.split_apk.partial' => n.android_split_apk_partial,
      'android.split_apk.cert_mismatch' => n.android_split_apk_cert_mismatch,
      'android.sdk_inventory.no_dex' => n.android_sdk_inventory_no_dex,
      'android.sdk_inventory.incomplete' =>
        (truncated == null || failed == null)
            ? null
            : n.android_sdk_inventory_incomplete(
                truncated: truncated, failed: failed),
      'android.native_hardening.not_provided' =>
        n.android_native_hardening_not_provided,
      'android.provider_exposed' => n.android_provider_exposed,
      'android.signing_block.unreadable' => reason == null
          ? null
          : n.android_signing_block_unreadable(reason: reason),
      'android.native_hardening.some_without_relro' =>
        (count == null || total == null)
            ? null
            : n.android_native_hardening_some_without_relro(
                count: count, total: total),
      'ios.entitlements.no_profile' => n.ios_entitlements_no_profile,
      'ios.entitlements.empty' => n.ios_entitlements_empty,
      'android.manifest.unparsed' =>
        reason == null ? null : n.android_manifest_unparsed(reason: reason),
      'android.dex.budget' => (name == null ||
              scannedBytes == null ||
              totalBytes == null ||
              percent == null)
          ? null
          : n.android_dex_budget(
              name: name,
              scannedBytes: scannedBytes,
              totalBytes: totalBytes,
              percent: percent,
            ),
      'android.dex.no_content' => n.android_dex_no_content,
      'android.dex.scan_summary' => (dexCount == null || bytes == null)
          ? null
          : n.android_dex_scan_summary(dexCount: dexCount, bytes: bytes),
      'android.dex.structure_anomaly' =>
        (name == null || codeValue == null || message == null)
            ? null
            : n.android_dex_structure_anomaly(
                name: name, code: codeValue, message: message),
      'android.dex.checksum_not_verified' => (name == null || limitMiB == null)
          ? null
          : n.android_dex_checksum_not_verified(name: name, limitMiB: limitMiB),
      'android.dex.structure_untrusted' => (count == null || names == null)
          ? null
          : n.android_dex_structure_untrusted(count: count, names: names),
      'android.dex.method_not_traversable' => (count == null || names == null)
          ? null
          : n.android_dex_method_not_traversable(count: count, names: names),
      'android.dex.method_budget' =>
        names == null ? null : n.android_dex_method_budget(names: names),
      'android.dex.method_entries_unreadable' => count == null
          ? null
          : n.android_dex_method_entries_unreadable(count: count),
      'android.dex.desynced_bodies' => (count == null || names == null)
          ? null
          : n.android_dex_desynced_bodies(count: count, names: names),
      'android.dex.method_semantics' => n.android_dex_method_semantics,
      // 这条说明是「DexClassLoader 加载进来的代码不在归档里」—— 静态结论对
      // 那部分代码不成立。文案早就在 6 个语言包里，只是这个 switch 没有 case，
      // 于是 6 种语言都退回英文原文。
      'android.dex.dynamic_loading' => n.android_dex_dynamic_loading,
      'android.dex.invoke_custom' =>
        count == null ? null : n.android_dex_invoke_custom(count: count),
      'android.container.anomaly' =>
        anomaly == null ? null : n.android_container_anomaly(anomaly: anomaly),
      // 结构异常（EOCD 条目数与实际不符）与「通用容器异常」同一个模板：
      // 正文就是那句英文/中文的结构说明。
      'android.container.structure_anomaly' =>
        anomaly == null ? null : n.android_container_anomaly(anomaly: anomaly),
      'android.container.decoy_entries' => (count == null || samples == null)
          ? null
          : n.android_container_decoy_entries(count: count, samples: samples),
      'android.manifest.attribute_start_nonstandard' => (count == null ||
              largest == null ||
              element == null ||
              standard == null)
          ? null
          : n.android_manifest_attribute_start_nonstandard(
              count: count,
              largest: largest,
              element: element,
              standard: standard,
            ),
      'android.manifest.attribute_size_nonstandard' =>
        (count == null || largest == null || standard == null)
            ? null
            : n.android_manifest_attribute_size_nonstandard(
                count: count,
                largest: largest,
                standard: standard,
              ),
      'android.manifest.namespace_chunk_nonstandard' =>
        (count == null || largest == null || standard == null)
            ? null
            : n.android_manifest_namespace_chunk_nonstandard(
                count: count,
                largest: largest,
                standard: standard,
              ),
      // AAB 资源表失败：清单字段仍然可信，只是资源引用没有落点。
      'android.aab_resources_unresolved' => aabFailure == null
          ? null
          : n.android_aab_resources_unresolved(failure: aabFailure),
      'android.manifest.unknown_chunk' => (count == null || chunks == null)
          ? null
          : n.android_manifest_unknown_chunk(count: count, chunks: chunks),
      // 字符串池前的诱饵 chunk：跳过但仍如实记录（V2.4.16）。
      'android.manifest.string_pool_prefix' => (count == null || offset == null)
          ? null
          : n.android_manifest_string_pool_prefix(
              count: count,
              offset: offset,
            ),
      // 其余加固信号（V2.4.11 一次补完，否则面板里仍会剩英文尾巴）。
      'android.container.missing_primary_dex' =>
        n.android_container_missing_primary_dex,
      'android.container.multiple_dex_files' => (count == null || names == null)
          ? null
          : n.android_container_multiple_dex_files(count: count, names: names),
      'android.container.dex_header_unreadable' => name == null
          ? null
          : n.android_container_dex_header_unreadable(name: name),
      'android.container.dex_header_not_standard' =>
        (name == null || header == null)
            ? null
            : n.android_container_dex_header_not_standard(
                name: name, header: header),
      'android.container.dex_in_native_library' => name == null
          ? null
          : n.android_container_dex_in_native_library(name: name),
      'android.container.unusual_native_library' => name == null
          ? null
          : n.android_container_unusual_native_library(name: name),
      'android.container.executable_in_assets' => name == null
          ? null
          : n.android_container_executable_in_assets(name: name),
      'android.container.resource_table_missing' =>
        n.android_container_resource_table_missing,
      'android.container.resource_table_too_small' => size == null
          ? null
          : n.android_container_resource_table_too_small(size: size),
      'android.native_symbols.budget' =>
        name == null ? null : n.android_native_symbols_budget(name: name),
      'android.native_symbols.not_traversable' =>
        (count == null || names == null)
            ? null
            : n.android_native_symbols_not_traversable(
                count: count, names: names),
      'android.native_symbols.skipped' =>
        count == null ? null : n.android_native_symbols_skipped(count: count),
      'android.native_symbols.truncated' => n.android_native_symbols_truncated,
      'android.native_symbols.semantics' => n.android_native_symbols_semantics,
      'android.native_symbols.unstripped' => (count == null || names == null)
          ? null
          : n.android_native_symbols_unstripped(count: count, names: names),
      // 选择阶段就被丢掉的库（连打开都没打开过）—— 与 `...symbols.skipped`
      // 不是一回事：那条是「打开了，但符号表条目读不出来」，这条是「根本没打开」。
      'android.native_symbols.not_scanned' => count == null
          ? null
          : n.android_native_symbols_not_scanned(count: count),
      'android.offline_static_analysis' => n.android_offline_static_analysis,
      'android.analysis.based_on_cooccurrence' =>
        n.android_analysis_based_on_cooccurrence,
      _ => null,
    };
    return localized ?? note.fallback;
  }

  /// 把「来源 id 列表」组装成**本地化**的一句话片段。
  ///
  /// 引擎只能产出 id（`photo_library` / `photo_picker` / `camera` / `clipboard`）
  /// —— 它不依赖 slang，产不出任何语言的成品句子。名字与分隔符都放在语言包里，
  /// 与 `coverageDimensionLabel` 同一思路：**JSON 里保留机器 id，
  /// UI 与 Markdown 显示本地化名字**。
  ///
  /// 参数缺失、不是列表、或列表为空时返回 `null`，调用方据此回退英文原文 ——
  /// 宁可显示英文，也不要显示一个空括号或半截句子。
  static String? _sourcesText(Object? arg, Translations t) {
    if (arg is! List) return null;
    final ids = arg.whereType<String>().toList();
    if (ids.isEmpty) return null;

    final names = t.security.sources;
    return ids
        .map((id) => switch (id) {
              'photo_library' => names.photo_library,
              'photo_picker' => names.photo_picker,
              'camera' => names.camera,
              'clipboard' => names.clipboard,
              'device_id' => names.device_id,
              'contacts' => names.contacts,
              'sms' => names.sms,
              'location' => names.location,
              'recording' => names.recording,
              'accessibility' => names.accessibility,
              'device_admin' => names.device_admin,
              'notification_listener' => names.notification_listener,
              _ => id,
            })
        .join(t.security.list_join);
  }

  /// 用**本地化的分隔符**连接一串已经是终值的名字（权限短名等）。
  ///
  /// 与 [_sourcesText] 的分工：那里的元素是**稳定 id**、要查表换成名字；
  /// 这里的元素本身已经是终值（`READ_MEDIA_IMAGES`），只有**分隔符**随语言变
  /// （en `", "` / 中文 `"、"`）。此前引擎直接 `join('、')`，于是英文界面里
  /// 出现中文顿号。
  ///
  /// 参数缺失或列表为空时返回 `null`，调用方据此回退英文原文。
  static String? _joinNames(Object? arg, Translations t) {
    if (arg is! List) return null;
    final names = arg.whereType<String>().toList();
    if (names.isEmpty) return null;
    return names.join(t.security.list_join);
  }

  /// 覆盖说明的**本地化文本**。
  ///
  /// 引擎产出的是 [CoverageEntry.noteCode]（稳定 id）+ [CoverageEntry.note]
  /// （英文回退）—— 引擎层不依赖 slang，产不出本地化文案。这里按 code 取
  /// 本地化文本，**认不出来就回退到英文 `note`**：
  ///
  /// - 宁可显示英文，也不要显示空白 —— 空白会被读成「没什么可说的」；
  /// - 参数缺失时同样回退，绝不渲染出未替换的 `{count}`。
  ///
  /// 没有 `noteCode` 时（老数据 / 测试手工构造）直接返回 `note`。
  static String? coverageNote(CoverageEntry entry, Translations t) {
    final code = entry.noteCode;
    if (code == null) return entry.note;

    final n = t.coverage.notes;
    final count = entry.noteArgs['count'];
    final reason = entry.noteArgs['reason'];
    // 「N 个里有多少没覆盖」这类说明要用总数。
    final total = entry.noteArgs['total'];
    final functions = entry.noteArgs['functions'];
    final attributed = entry.noteArgs['attributed'];
    // SDK 盘点的覆盖说明要用「截断几个 / 读不出几个」。
    final truncated = entry.noteArgs['truncated'];
    final failed = entry.noteArgs['failed'];
    // FairPlay 覆盖说明里的 cryptid。
    final cryptid = entry.noteArgs['cryptid'];
    // `ios.assets` 覆盖说明里的 rendition / 资产数。
    final renditions = entry.noteArgs['renditions'];
    final assets = entry.noteArgs['assets'];
    // Stage B 结构化覆盖说明的参数。
    final probed = entry.noteArgs['probed'];
    final nodes = entry.noteArgs['nodes'];
    final edges = entry.noteArgs['edges'];
    final coveredArg = entry.noteArgs['covered'];
    final audited = entry.noteArgs['audited'];

    final String? localized = switch (code) {
      'android.manifest.unparsed' =>
        reason == null ? null : n.android_manifest_unparsed(reason: reason),
      'android.permissions.manifest_unparsed' =>
        n.android_permissions_manifest_unparsed,
      'android.dex.no_content' => n.android_dex_no_content,
      'android.dex.structure_untrusted' =>
        count == null ? null : n.android_dex_structure_untrusted(count: count),
      'android.dex.strings_not_fully_scanned' => count == null
          ? null
          : n.android_dex_strings_not_fully_scanned(count: count),
      // Unicode 维度的 4 条说明。iOS 同名 3 条早已注册，Android 这 4 条一直
      // 只在 `coverageNote` 之外，中文界面上是英文原文。
      'android.dex.unicode_strings.no_content' =>
        n.android_dex_unicode_strings_no_content,
      'android.dex.unicode_strings.untrusted' => count == null
          ? null
          : n.android_dex_unicode_strings_untrusted(count: count),
      'android.dex.unicode_strings.truncated' =>
        n.android_dex_unicode_strings_truncated,
      'android.dex.unicode_strings.scope' =>
        n.android_dex_unicode_strings_scope,
      'android.dex.no_traversable_dex' => n.android_dex_no_traversable_dex,
      'android.dex.method_entries_unreadable' => count == null
          ? null
          : n.android_dex_method_entries_unreadable(count: count),
      'android.dex.no_traversable_bodies' =>
        n.android_dex_no_traversable_bodies,
      'android.dex.desynced_bodies' =>
        count == null ? null : n.android_dex_desynced_bodies(count: count),
      'android.artifacts.not_provided' => n.android_artifacts_not_provided,
      'android.artifacts.scope' => (count == null || total == null)
          ? null
          : n.android_artifacts_scope(count: count, total: total),
      'android.artifacts.truncated' => n.android_artifacts_truncated,
      'android.payload.not_provided' => n.android_payload_not_provided,
      'android.payload.no_candidates' => n.android_payload_no_candidates,
      'android.payload.truncated' => (probed == null || total == null)
          ? null
          : n.android_payload_truncated(probed: probed, total: total),
      'android.load_graph.not_provided' => n.android_load_graph_not_provided,
      'android.load_graph.incomplete' => (nodes == null || edges == null)
          ? null
          : n.android_load_graph_incomplete(nodes: nodes, edges: edges),
      'android.native_libraries.not_provided' =>
        n.android_native_libraries_not_provided,
      'android.native_libraries.partial' =>
        (coveredArg == null || total == null)
            ? null
            : n.android_native_libraries_partial(
                covered: coveredArg, total: total),
      'android.split_sampling.truncated' => (audited == null || total == null)
          ? null
          : n.android_split_sampling_truncated(audited: audited, total: total),
      'android.native_symbols.not_provided' =>
        n.android_native_symbols_not_provided,
      'android.native_symbols.skipped_for_budget' => count == null
          ? null
          : n.android_native_symbols_skipped_for_budget(count: count),
      'ios.macho.call_sites' => (attributed == null || total == null)
          ? null
          : n.ios_macho_call_sites(
              attributed: attributed,
              total: total,
              functions: functions ?? '?',
            ),
      'ios.macho.call_sites_unavailable' => n.ios_macho_call_sites_unavailable,
      'ios.assets.indexed' => (renditions == null || assets == null)
          ? null
          : n.ios_assets_indexed(renditions: renditions, assets: assets),
      'ios.assets.unparsed' =>
        reason == null ? null : n.ios_assets_unparsed(reason: reason),
      'ios.assets.unreadable' => n.ios_assets_unreadable,
      'ios.assets.missing' => n.ios_assets_missing,
      'ios.assets.unreferenced' => n.ios_assets_unreferenced,
      'ios.assets.absent' => n.ios_assets_absent,
      'ios.assets.not_scanned' => n.ios_assets_not_scanned,
      'android.arsc.missing' => n.android_arsc_missing,
      'android.arsc.empty' => n.android_arsc_empty,
      // 这两条此前在 limitationNoteText 里（那里没有对应 code 的 AnalysisNote），
      // 覆盖说明反而查不到本地化 —— 中文界面上这一格一直是英文。
      'android.cleartext_policy_unknown' => n.android_cleartext_policy_unknown,
      'android.cleartext_policy_target_sdk_unknown' =>
        n.android_cleartext_policy_target_sdk_unknown,
      // 同一类错：这两条只注册在 limitationNoteText 里，而引擎把它们当作
      // **覆盖说明**产出，覆盖网格因此一直是英文原文。
      //
      // 文案取自 `security.limitation_notes` —— 两条通道说的是同一件事，
      // 复制一份到 `coverage.notes` 只会让措辞日后漂移。
      'android.sdk_inventory.no_dex' =>
        t.security.limitation_notes.android_sdk_inventory_no_dex,
      'android.sdk_inventory.incomplete' =>
        (truncated == null || failed == null)
            ? null
            : t.security.limitation_notes.android_sdk_inventory_incomplete(
                truncated: truncated, failed: failed),
      // 同源的第二批：四条在 limitationNoteText 里注册过、覆盖网格里没有。
      'android.native_hardening.not_provided' =>
        t.security.limitation_notes.android_native_hardening_not_provided,
      'android.native_hardening.some_without_relro' =>
        (count == null || total == null)
            ? null
            : t.security.limitation_notes
                .android_native_hardening_some_without_relro(
                    count: count, total: total),
      'ios.entitlements.empty' =>
        t.security.limitation_notes.ios_entitlements_empty,
      'ios.entitlements.no_profile' =>
        t.security.limitation_notes.ios_entitlements_no_profile,
      'android.signature.not_read' => n.android_signature_not_read,
      'android.signature.unreadable' =>
        reason == null ? null : n.android_signature_unreadable(reason: reason),
      'android.signature.v1_undetermined' =>
        n.android_signature_v1_undetermined,
      'ios.info_plist.unparsed' => n.ios_info_plist_unparsed,
      'ios.usage_descriptions.not_read' => n.ios_usage_descriptions_not_read,
      'ios.privacy_manifest.absent' => n.ios_privacy_manifest_absent,
      'ios.executables.unscanned' =>
        count == null ? null : n.ios_executables_unscanned(count: count),
      'ios.encryption.encrypted' =>
        cryptid == null ? null : n.ios_encryption_encrypted(cryptid: cryptid),
      'ios.encryption.nested_encrypted' =>
        count == null ? null : n.ios_encryption_nested_encrypted(count: count),
      'ios.encryption.decrypted' => n.ios_encryption_decrypted,
      'ios.encryption.no_marker' => n.ios_encryption_no_marker,
      'ios.executables.truncated' => (count == null || total == null)
          ? null
          : n.ios_executables_truncated(count: count, total: total),
      'ios.macho.no_content' => n.ios_macho_no_content,
      'ios.macho.truncated' => n.ios_macho_truncated,
      'ios.native_symbols.no_symtab' => n.ios_native_symbols_no_symtab,
      'ios.native_symbols.unreadable' =>
        count == null ? null : n.ios_native_symbols_unreadable(count: count),
      'ios.native_symbols.stripped' => n.ios_native_symbols_stripped,
      'ios.signature.separate_step' => n.ios_signature_separate_step,
      'ios.unicode_strings.scope' => n.ios_unicode_strings_scope,
      'ios.unicode_strings.truncated' => n.ios_unicode_strings_truncated,
      'ios.unicode_strings.no_content' => n.ios_unicode_strings_no_content,
      _ => null,
    };
    return localized ?? entry.note;
  }

  /// 一条覆盖维度在界面上的单行呈现。
  ///
  /// 由 `AnalysisReport` 提供而不是写在页面里：状态文案、维度名、覆盖量的
  /// 拼法都只有这一份，界面与报告不会各自漂移。
  static String coverageEntryLine(CoverageEntry entry, Translations t) {
    final status = coverageStatusText(entry.status, t);
    final amount = entry.ratioText;
    final note = coverageNote(entry, t);
    return '$status  ${coverageDimensionLabel(entry.id, t)}'
        '${amount == null ? '' : '  $amount'}'
        '${note == null || note.isEmpty ? '' : '  —— $note'}';
  }

  /// 覆盖状态的本地化文本。UI 与 Markdown 共用。
  static String coverageStatusText(CoverageStatus status, Translations t) =>
      switch (status) {
        CoverageStatus.covered => t.coverage.covered,
        CoverageStatus.partial => t.coverage.partial,
        CoverageStatus.notCovered => t.coverage.not_covered,
        CoverageStatus.notApplicable => t.coverage.not_applicable,
        CoverageStatus.notScanned => t.coverage.not_scanned,
        CoverageStatus.failed => t.coverage.failed,
      };

  static void _diagnostics(
    StringBuffer sb,
    PackageAnalysisResult result,
    Translations t,
  ) {
    sb
      ..writeln('## ${t.apk_info.diagnostics}')
      ..writeln();

    if (result.diagnostics.isEmpty) {
      sb
        ..writeln(t.report.no_diagnostics)
        ..writeln();
      return;
    }

    sb
      ..writeln('| ${t.report.column_severity} | ${t.report.column_code} | '
          '${t.report.column_note} |')
      ..writeln('| --- | --- | --- |');
    for (final diagnostic in result.diagnostics) {
      sb.writeln('| ${AnalysisDiagnosticText.severity(diagnostic.severity, t)} '
          '| ${_escape(diagnostic.code)} '
          '| ${_escape(AnalysisDiagnosticText.text(diagnostic, t))} |');
    }
    sb.writeln();
  }

  // ---------------------------------------------------------------------------
  // 工具
  // ---------------------------------------------------------------------------

  /// 写一行字段。
  ///
  /// [displayValue] 用于覆盖「值」列的呈现（例如把 `UIDeviceFamily` 的
  /// 数字映射成设备名）。**状态与来源不受影响** —— 覆盖的只是可读性，
  /// 不是事实。
  static void _row(
    StringBuffer sb,
    String label,
    FieldValue<Object?> value, {
    String? displayValue,
  }) {
    final cell = displayValue ?? _valueCell(value);
    // 「说明」列走**共用**的呈现层：认得出 `diagnosticCode` 就本地化，
    // 否则退回英文原文。此前这里直接输出 `value.diagnostic`，
    // 中文报告里因此混进英文句子。
    final reason = FieldValueText.diagnostic(value, t) ?? '';
    sb.writeln('| ${_escape(label)} | ${_escape(cell)} '
        '| ${value.status.name} | ${value.source.name} '
        '| ${_escape(reason)} |');
  }

  /// iOS 图标配置摘要。
  ///
  /// 文案复用 `ios_info.icon_source_*`（与详情页图标目录同一份）：此前这里
  /// 硬编码 `primary` / `ipad` / `legacy file` 等英文，中文报告里会混进英文。
  static String _iconConfigSummary(
    IosIconConfiguration config,
    Translations t,
  ) {
    if (config.isEmpty) return '—';
    final parts = <String>[
      if (config.primary != null) t.ios_info.icon_source_primary,
      if (config.primaryIpad != null) t.ios_info.icon_source_ipad,
      if (config.alternate.isNotEmpty)
        '${t.ios_info.icon_source_alternate} ×${config.alternate.length}',
      if (config.legacyIconFiles.isNotEmpty)
        '${t.ios_info.icon_source_legacy} ×${config.legacyIconFiles.length}',
      if (config.legacyIconFile != null) t.ios_info.icon_source_legacy,
    ];
    return parts.join('<br>');
  }

  /// 值单元格的**原始**文本（尚未转义）。
  ///
  /// 没有值时给一个破折号，**不填默认值** —— 状态列会说明为什么没有。
  ///
  /// 刻意不在这里转义：转义只在写行时做一次。两处都转会把 `A | B` 变成
  /// `A \\| B`（多出一个反斜杠），显示出来就是错的。
  static String _valueCell(FieldValue<Object?> value) {
    if (!value.hasValue) return '—';
    final raw = value.value;
    if (raw is List) {
      if (raw.isEmpty) return '—';
      // Markdown 表格里不能有裸换行，用 `<br>` 分隔。
      return raw.map((e) => '$e').join('<br>');
    }
    return '$raw';
  }

  /// 转义竖线，避免把表格结构撑破。
  static String _escape(String value) =>
      value.replaceAll('|', r'\|').replaceAll('\n', ' ');

  /// 行内代码块里的值不做转义，但要防住反引号。
  static String _inline(String? value) {
    if (value == null) return '-';
    return '`${value.replaceAll('`', "'")}`';
  }

  /// 渲染 JSON 格式的安全报告。
  ///
  /// 结构化输出，便于后续自动化处理或归档。
  /// 报告 schema 版本。
  ///
  /// 只要**字段结构**有增删改就 +1 —— 脚本靠它判断能否解析这份报告。
  /// 与 `engineVersion` / `rulesVersion` 是三件不同的事：
  /// - 本字段变 → 报告结构变了，解析脚本要跟着改；
  /// - 引擎 / 规则版本变 → 结论可能变，但结构没变。
  /// 报告 schema 版本。
  ///
  /// **只在结构变化时递增**，与 `engineVersion` / `rulesVersion` 是三件事：
  /// 引擎换了但结构没变，消费者不需要改代码。
  ///
  /// v2：`coverage` 从「只有 hasGaps + limitations」扩成含结构化 `entries`。
  /// v3：补 `application.permissions`、`signatureSummary` 的平台详情、
  ///     以及一级字段 `network`。
  /// v4：B11 给 `findings[]` 补 `messageCode` / `recommendationCode` /
  ///     `relationshipCode` / `limitationCode`，给 `evidence[]` 补
  ///     `detailCode` / `locationCode`。**只增不改**：老消费者忽略新字段即可，
  ///     但「结构变了」这件事必须让脚本能判断出来。
  /// 报告结构版本。
  ///
  /// 5：新增 `fieldStatus` —— 逐字段的 status / source / diagnostic。
  /// 之前 JSON 里只有裸值，`absent` 与 `failed` 都只是 `null`，下游分不开。
  /// 6：`securitySummary.hasCoverageGaps` **改名为** `hasActualGaps`，并新增
  ///    `hasDeclaredLimitations` 与 `coverageGapCount`。旧字段恒为 true，
  ///    留着会让消费者继续误判；这是一次**破坏性**改名，所以必须升版本号。
  /// 7：新增 `platformFacts` —— 平台事实（组件、ABI、语言、密度、分包、ICP、
  ///    entitlements、URL scheme、嵌套 bundle…），每个字段自带 status / source。
  /// 8：新增顶层 `security`（盗 U 评估/制品清单/加载链/密封/官方基线）；
  ///    既有键名/类型不变。
  /// 9：新增 `fieldStatus` 之外的契约文件（`docs/contracts`），结构未破坏。
  /// 10：新增 `application.permissionDetails`（权限风险与保护级别）与顶层
  ///     `libraries`（库识别分组）。两者都是**可选**键：没有采集到时整体不出现，
  ///     而不是输出空数组假装「没有权限 / 没有 SDK」。
  /// 11：`signatureSummary.certificates` —— 包内证书的完整字段（序列号、
  ///     有效期、算法、密钥长度、SHA-256/SHA-1/MD5）。此前只有 apksigner
  ///     的签名者与 iOS 证书链的四个公开字段，界面能看到、导出拿不到。
  static const int reportSchemaVersion = ReportSchema.version;

  /// 一个字段的状态投影（JSON 用）。
  ///
  /// `status` 取 Dart 枚举名（camelCase），与 findings 里的 severity /
  /// confidence 一致 —— 消费者只需要一套命名。
  static Map<String, dynamic> _fieldStatus(FieldValue<Object?> value) => {
        'status': value.status.name,
        'source': value.source.name,
        if (FieldValueText.rawDiagnostic(value) case final d?) 'diagnostic': d,
        if (value.diagnosticCode != null)
          'diagnosticCode': value.diagnosticCode,
      };

  /// 自包含 HTML 报告。渲染同一份 JSON 数据，避免三种格式结论漂移。
  ///
  /// HTML 是给人读的：这里在**渲染用的数据副本**上给每条发现挂本地化文本
  /// （`findingLocalized` / `recommendationLocalized` / `verificationLocalized` /
  /// `limitationLocalized`）、覆盖条目挂本地化维度 / 状态 / 说明
  /// （`dimensionLocalized` / `statusLocalized` / `noteLocalized` / `ratioText`）
  /// 与引擎局限（`limitationsLocalized`），并附加能力视图（`capabilitySummary`）。
  /// JSON 契约本身不变 —— `renderJson` 仍然只输出英文回退 + 稳定 code。
  static String renderHtml(
    PackageAnalysisResult result,
    Translations t, {
    required DateTime generatedAt,
    bool securityOnly = false,
    AnalysisRun? analysisRun,
    ReportExtras? extras,
    String? aiSectionHtml,
  }) {
    final map = jsonDecode(renderJson(
      result,
      generatedAt: generatedAt,
      t: t,
      securityOnly: securityOnly,
      analysisRun: analysisRun,
      extras: extras,
    )) as Map<String, dynamic>;
    final security = result.security;
    if (security != null) {
      final rawFindings = (map['findings'] as List?) ?? const [];
      final localized = <Map<String, dynamic>>[];
      for (var i = 0; i < security.findings.length; i++) {
        final f = security.findings[i];
        final entry = i < rawFindings.length && rawFindings[i] is Map
            ? Map<String, dynamic>.from(rawFindings[i] as Map)
            : <String, dynamic>{
                'ruleId': f.ruleId,
                'severity': f.severity.name,
                'confidence': f.confidence.name,
              };
        entry['findingLocalized'] = findingText(f, t);
        entry['recommendationLocalized'] = recommendationText(f, t);
        entry['verificationLocalized'] = verificationText(f, t);
        entry['limitationLocalized'] = limitationText(f, t);
        // 证据来源也按界面语言呈现；`source` 仍是枚举名，留给程序读。
        final rawEvidence = entry['evidence'];
        if (rawEvidence is List) {
          entry['evidence'] = [
            for (final item in rawEvidence)
              if (item is Map)
                {
                  ...Map<String, dynamic>.from(item),
                  'sourceLocalized': evidenceSourceLabel(item['source'], t),
                }
              else
                item,
          ];
        }
        localized.add(entry);
      }
      map['findings'] = localized;
      final groups = capabilityGroups(security.findings);
      if (groups.isNotEmpty) {
        map['capabilitySummary'] = [
          for (final group in groups)
            {
              'label': _categoryLabel(group.category, t),
              'count': group.count,
              'rules': group.rules,
            },
        ];
      }
      final capabilityHits = aggregateCapabilities(security.findings);
      if (capabilityHits.isNotEmpty) {
        map['capabilityAggregate'] = [
          for (final hit in capabilityHits)
            {
              'label': capabilityLabel(hit.capability, t),
              'severity': SecurityLabelText.severity(hit.highestSeverity),
              'count': hit.count,
              'rules': hit.rules,
            },
        ];
      }
      // 覆盖表同样在渲染副本上挂本地化文本：维度名、状态、说明都要按界面
      // 语言呈现，否则中文导出里会是 `ios.infoPlist` 这样的机器 id 和英文
      // 回退说明。JSON 契约保持原样（仍只有 id / status / covered / limit / note）。
      final rawCoverage = map['coverage'];
      if (rawCoverage is Map) {
        final cov = Map<String, dynamic>.from(rawCoverage);
        final rawEntries = cov['entries'];
        final entries = security.coverage.entries;
        if (rawEntries is List) {
          final localizedEntries = <Map<String, dynamic>>[];
          for (var i = 0; i < rawEntries.length; i++) {
            final item = rawEntries[i];
            final entry = item is Map
                ? Map<String, dynamic>.from(item)
                : <String, dynamic>{};
            if (i < entries.length) {
              final e = entries[i];
              entry['dimensionLocalized'] = coverageDimensionLabel(e.id, t);
              entry['statusLocalized'] = coverageStatusText(e.status, t);
              entry['noteLocalized'] = coverageNote(e, t);
              entry['ratioText'] = e.ratioText;
            }
            localizedEntries.add(entry);
          }
          cov['entries'] = localizedEntries;
        }
        cov['limitationsLocalized'] = [
          for (final note in security.limitations) limitationNoteText(note, t),
        ];
        map['coverage'] = cov;
      }
      // 网络线索的类型 / 去混淆候选的解码方式：JSON 保留枚举名，HTML 给人读。
      final rawNetwork = map['network'];
      if (rawNetwork is Map) {
        final net = Map<String, dynamic>.from(rawNetwork);
        final rawClues = net['clues'];
        if (rawClues is List) {
          net['clues'] = [
            for (final item in rawClues)
              if (item is Map)
                {
                  ...Map<String, dynamic>.from(item),
                  'typeLocalized': networkClueTypeLabel(item['type'], t),
                }
              else
                item,
          ];
        }
        final rawDerived = net['derivedClues'];
        if (rawDerived is List) {
          net['derivedClues'] = [
            for (final item in rawDerived)
              if (item is Map)
                {
                  ...Map<String, dynamic>.from(item),
                  'typeLocalized': networkClueTypeLabel(item['type'], t),
                  'encodingLocalized':
                      networkDecodeEncodingLabel(item['encoding'], t),
                }
              else
                item,
          ];
        }
        map['network'] = net;
      }
    }
    return HtmlReport.render(map, t, aiSectionHtml: aiSectionHtml);
  }

  static String renderJson(
    PackageAnalysisResult result, {
    required DateTime generatedAt,
    required Translations t,
    bool securityOnly = false,
    AnalysisRun? analysisRun,
    ReportExtras? extras,
  }) {
    final security = result.security;
    final findings = findingsJson(security);

    final counts = <String, int>{};
    if (security != null) {
      for (final entry in security.countBySeverity().entries) {
        counts[entry.key.name] = entry.value;
      }
    }
    final worst = security?.highestRiskFinding;

    final map = <String, dynamic>{
      'reportSchemaVersion': reportSchemaVersion,
      // 报告标识：便于跨版本比对时把「同一份文件、同一次分析」的两份报告
      // 对齐。用文件 SHA-256 前 16 位 + 生成时间戳。
      'reportId': _reportId(result, generatedAt),
      'generatedAt': generatedAt.toUtc().toIso8601String(),
      'analysisRun': analysisRun == null
          ? null
          : {
              'id': analysisRun.id,
              'toolVersion': analysisRun.toolVersion,
              'appName': analysisRun.appName,
              'platform': analysisRun.platform.name,
              'packageSha256': analysisRun.packageSha256,
              'startedAt': analysisRun.startedAt.toUtc().toIso8601String(),
              'completedAt': analysisRun.completedAt?.toUtc().toIso8601String(),
              'status': analysisRun.status.code,
            },

      // 输入文件身份。SHA-256 缺失时是 null 而不是空串 —— 空串会被读成
      // 「哈希就是空的」。
      'inputArtifact': {
        'fileName': result.fileName.value,
        'sizeBytes': result.fileSize.value,
        'sha256': result.sha256.value,
      },

      // 逐字段的**状态**。Markdown 的表格里每行都有 status / source，
      // 而 JSON 此前只有裸值 —— 于是「应用确实没声明」（absent）与
      // 「我们没读到 / 读失败」（failed / wrongType / notRequested）
      // 在 JSON 里都只是一个 `null`，下游无从区分。
      //
      // 只覆盖 JSON 里**以裸值出现**的那些字段：值在 `inputArtifact` /
      // `application` 里，状态在这里，按同名 key 对齐。
      'fieldStatus': {
        'fileName': _fieldStatus(result.fileName),
        'sizeBytes': _fieldStatus(result.fileSize),
        'sha256': _fieldStatus(result.sha256),
        if (!securityOnly) ...{
          'appName': _fieldStatus(result.appName),
          'packageId': _fieldStatus(result.packageId),
          'version': _fieldStatus(result.version),
          'buildNumber': _fieldStatus(result.buildNumber),
          if (result.android?.permissions case final p?)
            'permissions': _fieldStatus(p),
        },
      },

      // 「仅安全检测」范围下，这些与安全无关的块整体不输出 ——
      // 保留了就不是「仅安全」了。
      // 平台事实（minSdk / 组件 / ABI / 语言 / 密度 / 分包 / ICP / entitlements
      // / URL scheme / 嵌套 bundle …）。此前 JSON 里**一个都没有** ——
      // 界面看得到、导出看不到。每个字段就地带 status / source。
      if (!securityOnly) 'platformFacts': result.toJson()['platformFacts'],

      if (!securityOnly) ...{
        'application': {
          'platform': result.platform.name,
          'appName': result.appName.value,
          'packageId': result.packageId.value,
          'version': result.version.value,
          'buildNumber': result.buildNumber.value,
          // 权限是「应用声明了什么能力」的一等事实，单列成数组。
          // 此前它只散落在逐权限的发现项里，消费者要拿这份清单
          // 得先解析 findings —— 那是把结构化数据当文本用。
          'permissions': result.android?.permissions.value ?? const <String>[],
          // 权限的**分级**不是界面装饰：同一个权限名在不同版本里的保护级别会变，
          // 归档时只存名字，半年后无法解释「当时为什么把它算作敏感」。
          // 只有采集到说明时才出现 —— 缺失不等于空数组。
          if (extras?.permissions case final facts?)
            'permissionDetails': [
              for (final fact in facts)
                {
                  'name': fact.name,
                  'shortName': fact.shortName,
                  'risk': fact.risk.name,
                  'protection': fact.base?.name,
                  'protectionLevel': fact.raw,
                  'flags': fact.flags,
                },
            ],
        },

        // 签名只给**结论**：平台特有的细节（方案、指纹、退出码）留在各自的
        // 平台信息里。`conclusive` 单列，免得消费者把 inconclusive 读成通过。
        'signatureSummary': {
          'verdict': result.signatureVerdict.name,
          'conclusive': result.signatureVerdict.isConclusive,
          // 平台特有的**详情**（方案、签名者、工具结论）此前只在 Markdown 的
          // 平台小节里，JSON 消费者看不到。这里补上，但**不**放指纹之外的
          // 原始输出 —— 那是「技术摘要」的事。
          if (result.android?.signature case final s?) ...{
            'schemes': s.verifiedSchemes.toList()..sort(),
            'signers': [
              for (final signer in s.signers)
                {
                  'index': signer.index,
                  'subjectDn': signer.subjectDn,
                  'sha256': signer.sha256Digest,
                  'sha1': signer.sha1Digest,
                  'keyAlgorithm': signer.keyAlgorithm,
                  'keySizeBits': signer.keySizeBits,
                },
            ],
            'toolExecuted': s.toolExecuted,
            'exitCode': s.exitCode,
          },
          // 证书事实（v11）：平台无关，Android 本地读取 + iOS 证书链。
          // null = 没采集；空数组 = 采集过但没有证书。
          if (extras?.certificates case final certificates?)
            'certificates': [
              for (final certificate in certificates) certificate.toJson(),
            ],
          if (result.ios?.codeSign case final c?) ...{
            'codesignStatus': c.status.name,
            'toolExecuted': c.toolExecuted,
            'exitCode': c.exitCode,
          },
          // 签名材料的**静态**概况：密封清单条目数与证书链公开字段。
          // 与 codesign 的结论并列而不是合并 —— 材料存在 ≠ 签名有效。
          if (result.ios?.signatureMaterials case final m?) ...{
            'hasCodeSignatureDirectory': m.hasCodeSignatureDirectory,
            'codeSignatureEntries': m.codeSignatureEntries,
            if (m.codeResources case final cr?)
              'codeResources': {
                'sealedFileCount': cr.sealedFileCount,
                'ruleCount': cr.ruleCount,
                'isV2': cr.isV2,
                'parsed': cr.isParsed,
                if (cr.parseFailure != null) 'parseFailure': cr.parseFailure,
              },
            if (m.certificateChain case final chain?)
              'certificates': [
                for (final certificate in chain.certificates)
                  {
                    'subjectCommonName': certificate.subjectCommonName,
                    'issuerCommonName': certificate.issuerCommonName,
                    'notBefore':
                        certificate.notBefore?.toUtc().toIso8601String(),
                    'notAfter': certificate.notAfter?.toUtc().toIso8601String(),
                    'serialNumber': certificate.serialNumberHex,
                    'issuerLooksLikeApple': certificate.issuerLooksLikeApple,
                  },
              ],
          },
        },
      },

      if (!securityOnly)
        if (extras?.libraries case final libs?)
          'libraries': _librariesJson(libs),

      // SBOM 组件：跨次分析可比较的归一化身份（含版本）。没有采集时整键
      // 不出现；采集到零组件时 components 是空数组。
      if (!securityOnly)
        if (extras?.components case final components?)
          'sbom': {
            'componentCount': components.length,
            'components': [
              for (final component in components)
                {
                  'id': component.id,
                  'name': component.name,
                  'version': component.version,
                  'ecosystem': component.ecosystem.name,
                  'platform': component.platform.name,
                  'purl': component.purl,
                  if (component.licenses.isNotEmpty)
                    'licenses': component.licenses,
                },
            ],
          },

      if (!securityOnly)
        if (extras?.vulnerabilities case final vulns?)
          'vulnerabilities': {
            'database': {
              'source': 'osv',
              'loaded': vulns.databaseLoaded,
              'entries': vulns.vulnerabilityCount,
              'enrichmentEntries': vulns.enrichmentCount,
            },
            'componentCount': vulns.componentCount,
            'hits': [
              for (final hit in vulns.hits)
                {
                  'id': hit.match.vulnerability.id,
                  'aliases': hit.match.vulnerability.aliases,
                  'summary': hit.match.vulnerability.summary,
                  'severity': hit.severity,
                  'cvssVector': hit.match.vulnerability.cvssVector,
                  'cvssType': hit.match.vulnerability.cvssType,
                  'cvssScore': hit.match.vulnerability.cvssScore,
                  if (hit.match.vulnerability.published != null)
                    'published': hit.match.vulnerability.published,
                  if (hit.match.vulnerability.modified != null)
                    'modified': hit.match.vulnerability.modified,
                  if (hit.match.vulnerability.references.isNotEmpty)
                    'references': [
                      for (final reference
                          in hit.match.vulnerability.references)
                        reference.toJson(),
                    ],
                  'purl': hit.match.purl,
                  'version': hit.match.version,
                  'coordinate': hit.coordinate,
                  'ecosystem': hit.ecosystem,
                },
            ],
          },

      if (!securityOnly)
        if (extras?.secrets case final secrets?)
          'secrets': _secretsJson(secrets),

      // 误报处置：指纹 → 结论。只写用户确实标过的项；没标就整键不出现，
      // 避免把「没处置」读成「已接受」。
      if (!securityOnly)
        if (extras?.dispositions case final dispositions?
            when dispositions.isNotEmpty)
          'dispositions': dispositions,

      'securitySummary': security == null
          ? null
          : {
              'engineVersion': security.engineVersion,
              'rulesVersion': security.rulesVersion,
              // **两个信号分开给**。此前只有一个 `hasCoverageGaps`，它把
              // 「引擎无条件声明的方法论局限」也算进来，于是恒为 true ——
              // 消费者据此判断「这份结论可不可信」会永远得到「不可信」。
              // `hasActualGaps` 只看结构化覆盖与 UNKNOWN 级发现。
              'hasActualGaps': security.hasActualGaps,
              'hasDeclaredLimitations': security.hasDeclaredLimitations,
              'coverageGapCount': security.coverageGapCount,
              'includesRuntimeEvidence': security.includesRuntimeEvidence,
              'counts': counts,
              'highestRiskRuleId': worst?.ruleId,
              'highestRiskSeverity': worst?.severity.name,
            },

      // Phase C：顶层 `security` 对象。
      //
      // v8 schema 早已为 artifacts/loadGraph 预留键与完整 $defs；2.10.7
      // Stage B 只是把引擎已经算出的值真正写进来，因此**不升 schema 版本**。
      // `null` 仍然表示「本次未产出」，不是「包里没有制品/加载边」。
      'security': security == null
          ? null
          : {
              'evidence': [
                for (final ev in security.evidence)
                  {
                    'id': ev.evidenceId,
                    'source': ev.source.name,
                    'location': ev.location,
                    'detail': ev.detail,
                    'locationCode': ev.locationCode,
                    'detailCode': ev.detailCode,
                  },
              ],
              'cryptoTheft': security.cryptoTheft == null
                  ? null
                  : cryptoTheftJson(security.cryptoTheft!),
              'artifacts': security.artifacts == null
                  ? null
                  : artifactInventoryJson(security.artifacts!),
              'loadGraph': security.loadGraph == null
                  ? null
                  : loadGraphJson(security.loadGraph!),
              'seal': security.seal == null ? null : sealJson(security.seal!),
              'baseline': security.baseline == null
                  ? null
                  : baselineJson(security.baseline!),
            },

      // 网络端点：静态提取到的主机名与 IP。空表示本次没提取到（或没做），
      // 不表示「没有网络行为」。
      'network': {
        'domains': security?.network.domains ?? const <String>[],
        'ips': security?.network.ips ?? const <String>[],
        'clues': [
          if (security != null)
            for (final clue in security.network.clues)
              {
                'id': clue.id,
                'type': clue.type.name,
                'value': clue.value,
                if (clue.sourcePath != null) 'sourcePath': clue.sourcePath,
                if (clue.context != null) 'context': clue.context,
              },
        ],
        // 去混淆候选：由编码字符串解码推导，与字面线索严格分开。
        'derivedClues': [
          if (security != null)
            for (final clue in security.network.derivedClues) clue.toJson(),
        ],
      },

      // 分包一致性。`null` 表示**没查**（单 APK 或本次未做这项检查）——
      // 与「查了没问题」（对象存在且 issues 为空）必须分得开。
      // 消费方读 `isFullyChecked` 判断结论是否覆盖全部分包。
      if (!securityOnly)
        'splitConsistency': switch (result.splitConsistency) {
          null => null,
          final s => {
              'checkedCount': s.checkedCount,
              'totalCount': s.totalCount,
              'isFullyChecked': s.isFullyChecked,
              'uncheckedCount': s.uncheckedCount,
              'issues': s.issues,
            },
        },

      'findings': findings,

      // 加固包范围提示（仅渲染用，不在 JSON 契约里）：只在检测到
      // `ANDROID-PACKER` 时出现，供 HTML 在顶部挂一条与安全页相同的横幅。
      if (security != null)
        if (hardeningBanner(security.findings, t) case final banner?)
          'hardeningBannerLocalized': {
            'title': banner.title,
            'body': banner.body,
          },

      // 安全引擎视角的覆盖情况。      //
      // `entries` 是**结构化**的逐维度状态（稳定 id + 可判定状态）；
      // `limitations` 是给人读的句子。两者都在：程序用前者，
      // 人读后者，且不必从文本里反推状态。
      // 结构化覆盖 + 人读限制句；语义见 coverageJson 的文档。
      'coverage': coverageJson(security),

      if (!securityOnly)
        'diagnostics': [
          for (final d in result.diagnostics)
            {
              'severity': d.severity.name,
              'code': d.code,
              'message': d.message,
              'source': d.source?.name,
            },
        ],

      // 引擎与规则版本单列成一级字段，方便脚本在不解析 findings 的情况下
      // 判断「这份报告是用哪套规则跑出来的」。
      'engineVersions': {
        if (security != null) 'security': security.engineVersion,
      },
      'rulesVersions': {
        if (security != null) 'security': security.rulesVersion,
      },

      // 报告级的「未执行 / 无法确认」，与上面的 coverage 不是一回事。
      // v15：从字符串数组改为 `{code, text}` —— 消费方能按 code 分支/统计，
      // 不必匹配翻译后的句子。text 是给人读的回退。
      if (!securityOnly)
        'limitations': [
          for (final fact in reportLimitationFacts(result, t))
            {'code': fact.code, 'text': fact.text},
        ],
    };

    const encoder = JsonEncoder.withIndent('  ');
    return '${encoder.convert(map)}\n';
  }

  static String _reportId(PackageAnalysisResult result, DateTime at) {
    final sha = result.sha256.value ?? '';
    final short = sha.length >= 16 ? sha.substring(0, 16) : sha;
    return '$short-${at.toUtc().millisecondsSinceEpoch}';
  }

  static String _platformLabel(
    PackageAnalysisResult result,
    Translations t,
  ) =>
      switch (result.platform) {
        // 「Android」是平台名，不是界面文案，因此不进 i18n。
        PackagePlatform.android => 'Android',
        PackagePlatform.ios => t.ios_info.platform_badge,
        PackagePlatform.unknown => '-',
      };
}

/// 能力视图的一条分组：主题 + 发现条数 + 规则 id（排序去重）。
class CapabilityGroup {
  /// 检测主题（`SecurityCategory`）。
  final SecurityCategory category;

  /// 该主题下的发现条数（已排除 `isMeta`）。
  final int count;

  /// 该主题命中的规则 id（排序去重）。
  final List<String> rules;

  const CapabilityGroup({
    required this.category,
    required this.count,
    required this.rules,
  });
}
