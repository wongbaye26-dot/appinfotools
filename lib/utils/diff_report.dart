import 'dart:convert';

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/models/analysis/package_analysis_result.dart';
import 'package:apk_info_tool/models/analysis/package_diff_adapter.dart';
import 'package:apk_info_tool/utils/diff_labels.dart';
import 'package:apk_info_tool/utils/html_report.dart';
import 'package:path/path.dart' as path;

/// 把两份包的差异渲染成一份**独立**报告。
///
/// ## 为什么是独立文档而不是「现有报告加一节」（§17.4-4 / D4）
///
/// 现有报告的输入是**一个**文件：`inputArtifact`、`reportId`、`suggestedFileName`
/// 这些字段都建立在「一个输入」之上。把差异塞进去会让它们全部语义变形
/// （`inputArtifact` 到底指哪一份？）。因此差异报告**自己一份 schema 与版本号**，
/// `AnalysisReport.reportSchemaVersion` **不动**。
///
/// ## 多端同源
///
/// UI（`diff_page.dart`）、Markdown、JSON、HTML 都调 [diffOf] 拿同一份
/// [PackageDiff]，再共用 [DiffLabels] 把机器 id 变成文案。各处各自实现一遍
/// 必然漂移 —— 用户会看到界面说「变更」、报告说「新增」。
///
/// ## 两个必须保留的区别
///
/// 1. **「无法比较」不是「没有差异」**：任一侧「我们没读到」时，条目进
///    「无法比较」区并带状态与原因，绝不与「新增 / 删除 / 变更」混排；
/// 2. **JSON 保留机器 id**（`android.minSdkVersion` 这类），Markdown 显示
///    本地化名字 —— 与覆盖维度同一套口径。
class DiffReport {
  DiffReport._();

  /// 差异报告的 schema 版本。
  ///
  /// **与 `AnalysisReport.reportSchemaVersion` 各管各的**：两者结构不同、
  /// 消费者不同（差异报告的输入是**两个**文件）。刻意用一个不同的字段名，
  /// 这样「把差异报告喂给只认单文件报告的脚本」会直接找不到版本号而失败，
  /// 而不是拿着 v4 的假设去解析一份完全不同的结构。
  ///
  /// v1：初版。`fields[]`（id / kind / left / right）+ `sets[]`
  ///     （id / comparable / added / removed / common）+ `summary`。
  static const int schemaVersion = 1;

  /// 渲染 Markdown 报告。
  ///
  /// [generatedAt] 由调用方给出，不读系统时钟 —— 测试才能固定输出。
  static String render(
    PackageAnalysisResult left,
    PackageAnalysisResult right,
    Translations t, {
    required DateTime generatedAt,
  }) {
    final diff = diffOf(left, right);
    final sb = StringBuffer();

    _header(sb, left, right, t, generatedAt);
    _summary(sb, diff, t);

    final fieldChanges = diff.fields
        .where((f) =>
            f.kind == DiffKind.added ||
            f.kind == DiffKind.removed ||
            f.kind == DiffKind.changed)
        .toList();
    final fieldUnknown =
        diff.fields.where((f) => f.kind == DiffKind.unknown).toList();
    final setChanges =
        diff.sets.where((s) => s.comparable && !s.isSame).toList();
    final setUnknown = diff.sets.where((s) => !s.comparable).toList();

    if (fieldChanges.isNotEmpty) {
      sb
        ..writeln('## ${t.diff.section_fields}')
        ..writeln()
        ..writeln('| ${t.report.column_field} | ${t.diff.report_left} | '
            '${t.diff.report_right} | ${t.diff.column_kind} |')
        ..writeln('| --- | --- | --- | --- |');
      for (final f in fieldChanges) {
        _fieldRow(sb, f, t);
      }
      sb.writeln();
    }

    if (setChanges.isNotEmpty) {
      // 安全集合的成员是稳定身份（规则 id / 覆盖维度 id），报告里换成
      // 人话 —— 与界面共用同一份映射，否则「界面说中文、报告说 ANDROID-XXX」。
      final ruleTitles = DiffLabels.findingTitles(left, right, t);
      sb.writeln('## ${t.diff.section_sets}');
      sb.writeln();
      for (final s in setChanges) {
        _setSection(sb, s, t, ruleTitles);
      }
    }

    if (fieldUnknown.isNotEmpty || setUnknown.isNotEmpty) {
      sb
        ..writeln('## ${t.diff.section_unknown}')
        ..writeln()
        // 先给口径再给数据：读者看到一片「无法比较」时要知道那不是「没差异」。
        ..writeln('> ${t.diff.unknown_field_hint}')
        ..writeln();
      if (fieldUnknown.isNotEmpty) {
        sb
          ..writeln('| ${t.report.column_field} | ${t.diff.report_left} | '
              '${t.diff.report_right} | ${t.diff.column_kind} |')
          ..writeln('| --- | --- | --- | --- |');
        for (final f in fieldUnknown) {
          _fieldRow(sb, f, t);
        }
        sb.writeln();
      }
      for (final s in setUnknown) {
        sb
          ..writeln('### ${_escape(DiffLabels.set(s.id, t))}')
          ..writeln()
          ..writeln(t.diff.unknown_set_hint)
          ..writeln();
      }
    }

    // 范围说明放最后：它解释的是「这份报告为什么没有发现项那一节」，
    // 读者读完全文再看到它才明白少了什么。
    sb
      ..writeln('## ${t.diff.section_scope}')
      ..writeln()
      ..writeln(t.diff.report_scope_note);

    return '${sb.toString().trimRight()}\n';
  }

  /// 渲染自包含 HTML 报告（无脚本、无外部资源，离线可打开）。
  ///
  /// 与单包报告（`HtmlReport`）共用同一套样式表、目录锚点与 `<details>`
  /// 折叠交互；内容与 Markdown 报告同源同口径（字段 / 集合 / 无法比较 / 范围），
  /// 只是换成 HTML 呈现。所有动态文本经 `HtmlEscape` 转义。
  ///
  /// [generatedAt] 由调用方给出，不读系统时钟 —— 测试才能固定输出。
  static String renderHtml(
    PackageAnalysisResult left,
    PackageAnalysisResult right,
    Translations t, {
    required DateTime generatedAt,
  }) {
    final diff = diffOf(left, right);
    final fieldChanges = diff.fields
        .where((f) =>
            f.kind == DiffKind.added ||
            f.kind == DiffKind.removed ||
            f.kind == DiffKind.changed)
        .toList();
    final fieldUnknown =
        diff.fields.where((f) => f.kind == DiffKind.unknown).toList();
    final setChanges =
        diff.sets.where((s) => s.comparable && !s.isSame).toList();
    final setUnknown = diff.sets.where((s) => !s.comparable).toList();
    final ruleTitles = DiffLabels.findingTitles(left, right, t);
    final changeCount = fieldChanges.length + setChanges.length;
    final leftName = left.fileName.value ?? '—';
    final rightName = right.fileName.value ?? '—';

    final b = StringBuffer();
    b.writeln('<!doctype html>');
    b.writeln(
        '<html lang="${_html(t.$meta.locale.languageTag)}"><head><meta charset="utf-8">');
    b.writeln(
        '<meta name="viewport" content="width=device-width, initial-scale=1">');
    b.writeln(
        '<title>${_html(t.diff.report_title)} · ${_html(leftName)} vs ${_html(rightName)}</title>');
    b.writeln('<style>');
    b.writeln(HtmlReport.styleSheet);
    b.writeln(_extraCss);
    b.writeln('</style></head><body><main>');

    // 头部：两侧文件名、平台、生成时间与 schema 版本。
    b.writeln('<header><div class="meta">${_html(t.diff.report_title)}</div>');
    b.writeln(
        '<h1>${_html(leftName)} <span class="vs">vs</span> ${_html(rightName)}</h1>');
    b.writeln(
        '<div class="meta">${_html(t.report.platform)} ${_html(_platformLabel(left))}<br>');
    b.writeln(
        '${_html(t.diff.report_left)} ${_html(leftName)} · ${_html(t.diff.report_right)} ${_html(rightName)}<br>');
    b.writeln(
        '${_html(t.report.generated_at)} ${_html(generatedAt.toUtc().toIso8601String())} · ${_html(t.html_report.schema)} $schemaVersion</div></header>');

    // 统计卡片：差异项 / 无法比较字段 / 无法比较集合。
    b.writeln('<div class="cards">');
    b.writeln(_card('$changeCount', _html(t.diff.html_stat_differences)));
    b.writeln(_card(
        '${diff.unknownFieldCount}', _html(t.diff.html_stat_unknown_fields)));
    b.writeln(_card(
        '${setUnknown.length}', _html(t.diff.html_stat_uncomparable_sets)));
    b.writeln('</div>');
    b.writeln(
        '<div class="note">${_html(diff.hasChanges ? t.diff.summary_changes(count: changeCount) : t.diff.summary_same)}</div>');
    // 口径写在摘要下面：报告会被单独转发出去，读者未必看过界面。
    b.writeln('<div class="callout">${_html(t.diff.report_note)}</div>');

    final sections = <(String, String)>[
      if (fieldChanges.isNotEmpty) ('fields', t.diff.section_fields),
      if (setChanges.isNotEmpty) ('sets', t.diff.section_sets),
      if (fieldUnknown.isNotEmpty || setUnknown.isNotEmpty)
        ('unknown', t.diff.section_unknown),
      ('scope', t.diff.section_scope),
    ];
    b.writeln(
        '<nav class="toc">${sections.map((s) => '<a href="#${s.$1}">${_html(s.$2)}</a>').join()}</nav>');

    if (fieldChanges.isNotEmpty) {
      _htmlSection(
        b,
        id: 'fields',
        title: t.diff.section_fields,
        body: (out) => _htmlFieldTable(out, fieldChanges, t),
      );
    }

    if (setChanges.isNotEmpty) {
      _htmlSection(
        b,
        id: 'sets',
        title: t.diff.section_sets,
        body: (out) {
          for (final s in setChanges) {
            out.writeln('<h3>${_html(DiffLabels.set(s.id, t))}</h3>');
            out.writeln(
                '<table><thead><tr><th>${_html(t.diff.column_change)}</th><th>${_html(t.diff.column_members)}</th></tr></thead><tbody>');
            if (s.added.isNotEmpty) {
              out.writeln(
                  '<tr><td class="added">${_html(t.diff.added_count(count: s.added.length))}</td>'
                  '<td>${_htmlMembers(s.added, s.id, ruleTitles, t)}</td></tr>');
            }
            if (s.removed.isNotEmpty) {
              out.writeln(
                  '<tr><td class="removed">${_html(t.diff.removed_count(count: s.removed.length))}</td>'
                  '<td>${_htmlMembers(s.removed, s.id, ruleTitles, t)}</td></tr>');
            }
            out.writeln('</tbody></table>');
            if (s.common.isNotEmpty) {
              // 未变的成员只报条数不列出：差异报告的读者关心的是变化。
              out.writeln(
                  '<div class="note">${_html(t.diff.common_count(count: s.common.length))}</div>');
            }
          }
        },
      );
    }

    if (fieldUnknown.isNotEmpty || setUnknown.isNotEmpty) {
      _htmlSection(
        b,
        id: 'unknown',
        title: t.diff.section_unknown,
        body: (out) {
          out.writeln(
              '<div class="callout">${_html(t.diff.unknown_field_hint)}</div>');
          if (fieldUnknown.isNotEmpty) {
            _htmlFieldTable(out, fieldUnknown, t);
          }
          for (final s in setUnknown) {
            out.writeln('<h3>${_html(DiffLabels.set(s.id, t))}</h3>');
            out.writeln(
                '<div class="note">${_html(t.diff.unknown_set_hint)}</div>');
          }
        },
      );
    }

    _htmlSection(
      b,
      id: 'scope',
      title: t.diff.section_scope,
      body: (out) => out.writeln(
          '<div class="note">${_html(t.diff.report_scope_note)}</div>'),
    );

    b.writeln(
        '<footer>${_html(t.diff.report_title)} · ${_html(t.html_report.schema)} $schemaVersion</footer>');
    b.writeln('</main></body></html>');
    return '${b.toString().trimRight()}\n';
  }

  /// 渲染 JSON 报告。
  ///
  /// 结构化输出，便于自动化对照两个版本的包。字段与集合都用**机器 id**，
  /// 程序按 id 取本地化名字（与覆盖维度同一套口径）。
  static String renderJson(
    PackageAnalysisResult left,
    PackageAnalysisResult right, {
    required DateTime generatedAt,
  }) {
    final diff = diffOf(left, right);
    final map = <String, dynamic>{
      'diffReportSchemaVersion': schemaVersion,
      'reportId': _reportId(left, right, generatedAt),
      'generatedAt': generatedAt.toUtc().toIso8601String(),
      // 两侧同平台才有意义；调用方负责拦住跨平台（`samePlatform`）。
      'platform': left.platform.name,
      'left': _side(left),
      'right': _side(right),
      'summary': {
        'hasChanges': diff.hasChanges,
        // `unknown` **不算差异**，但也不代表「没差异」—— 单独给一个计数，
        // 免得消费者只看 `hasChanges: false` 就下结论。
        'differenceCount': diff.fields
                .where((f) =>
                    f.kind != DiffKind.same && f.kind != DiffKind.unknown)
                .length +
            diff.sets.where((s) => s.comparable && !s.isSame).length,
        'unknownFieldCount': diff.unknownFieldCount,
        'notComparableSetCount': diff.sets.where((s) => !s.comparable).length,
      },
      'fields': [
        for (final f in diff.fields)
          {
            'id': f.id,
            'kind': f.kind.name,
            // 两侧的**原始**状态都带上：消费者要能分辨「左边没有」与
            // 「左边没读到」—— 只看 kind 会丢掉这个区别。
            'left': _fieldValue(f.left),
            'right': _fieldValue(f.right),
          },
      ],
      'sets': [
        for (final s in diff.sets)
          {
            'id': s.id,
            'comparable': s.comparable,
            'added': s.added,
            'removed': s.removed,
            'common': s.common,
          },
      ],
    };

    const encoder = JsonEncoder.withIndent('  ');
    return '${encoder.convert(map)}\n';
  }

  /// 建议的文件名。
  ///
  /// 两侧的文件名都带上：只留一侧会让「拿两份差异报告对照」时分不清方向。
  static String suggestedFileName(
    PackageAnalysisResult left,
    PackageAnalysisResult right, {
    required String extension,
    required DateTime generatedAt,
  }) {
    final stamp = generatedAt
        .toUtc()
        .toIso8601String()
        .replaceAll(':', '')
        .replaceAll('-', '')
        .split('.')
        .first;
    return '${_stem(left)}_vs_${_stem(right)}_diff_$stamp.$extension';
  }

  // ---------------------------------------------------------------------------
  // 各段
  // ---------------------------------------------------------------------------

  static void _header(
    StringBuffer sb,
    PackageAnalysisResult left,
    PackageAnalysisResult right,
    Translations t,
    DateTime generatedAt,
  ) {
    sb
      ..writeln('# ${t.diff.report_title}')
      ..writeln()
      ..writeln('- ${t.diff.report_left}: ${_inline(left.fileName.value)}')
      ..writeln('- ${t.diff.report_right}: ${_inline(right.fileName.value)}')
      ..writeln('- ${t.report.platform}: ${_platformLabel(left)}')
      ..writeln('- ${t.report.generated_at}: '
          '${generatedAt.toUtc().toIso8601String()}')
      ..writeln();
  }

  static void _summary(
    StringBuffer sb,
    PackageDiff diff,
    Translations t,
  ) {
    final changes = diff.fields
            .where((f) =>
                f.kind == DiffKind.added ||
                f.kind == DiffKind.removed ||
                f.kind == DiffKind.changed)
            .length +
        diff.sets.where((s) => s.comparable && !s.isSame).length;
    sb
      ..writeln('## ${t.diff.section_summary}')
      ..writeln()
      ..writeln(
          '- ${diff.hasChanges ? t.diff.summary_changes(count: changes) : t.diff.summary_same}');
    if (diff.unknownFieldCount > 0) {
      sb.writeln('- ${t.diff.summary_unknown(count: diff.unknownFieldCount)}');
    }
    sb
      ..writeln()
      // 口径写在摘要下面：报告会被单独转发出去，读者未必看过界面。
      ..writeln('> ${t.diff.report_note}')
      ..writeln();
  }

  static void _fieldRow(StringBuffer sb, FieldDiff f, Translations t) {
    sb.writeln('| ${_escape(DiffLabels.field(f.id, t))} '
        '| ${_escape(_valueText(f.id, f.left, t))} '
        '| ${_escape(_valueText(f.id, f.right, t))} '
        '| ${_escape(DiffLabels.kind(f.kind, t))} |');
  }

  static void _setSection(
    StringBuffer sb,
    SetDiff s,
    Translations t,
    Map<String, String> ruleTitles,
  ) {
    sb
      ..writeln('### ${_escape(DiffLabels.set(s.id, t))}')
      ..writeln()
      ..writeln('| ${t.diff.column_change} | ${t.diff.column_members} |')
      ..writeln('| --- | --- |');
    if (s.added.isNotEmpty) {
      sb.writeln('| ${_escape(t.diff.added_count(count: s.added.length))} '
          '| ${_escape(_members(s.added, s.id, ruleTitles, t))} |');
    }
    if (s.removed.isNotEmpty) {
      sb.writeln('| ${_escape(t.diff.removed_count(count: s.removed.length))} '
          '| ${_escape(_members(s.removed, s.id, ruleTitles, t))} |');
    }
    sb.writeln();
    if (s.common.isNotEmpty) {
      // 未变的成员**只报条数不列出**：差异报告的读者关心的是变化，
      // 把上千条未变域名铺进报告会把它淹掉。
      sb
        ..writeln(t.diff.common_count(count: s.common.length))
        ..writeln();
    }
  }

  // ---------------------------------------------------------------------------
  // HTML 辅助
  // ---------------------------------------------------------------------------

  static const String _extraCss = '''
h3{font-size:14px;margin:18px 0 8px}
.vs{color:var(--muted);font-weight:400;font-size:20px}
.added{color:var(--green);font-weight:700}.removed{color:var(--red);font-weight:700}
.changed{color:var(--amber);font-weight:700}.unknown{color:var(--muted)}
''';

  static void _htmlSection(
    StringBuffer b, {
    required String id,
    required String title,
    required void Function(StringBuffer out) body,
  }) {
    b.writeln(
        '<details class="section" id="$id" open><summary><h2>${_html(title)}</h2></summary>');
    body(b);
    b.writeln('</details>');
  }

  static void _htmlFieldTable(
    StringBuffer b,
    List<FieldDiff> fields,
    Translations t,
  ) {
    b.writeln('<table><thead><tr><th>${_html(t.report.column_field)}</th>'
        '<th>${_html(t.diff.report_left)}</th><th>${_html(t.diff.report_right)}</th>'
        '<th>${_html(t.diff.column_kind)}</th></tr></thead><tbody>');
    for (final f in fields) {
      b.writeln('<tr><td>${_html(DiffLabels.field(f.id, t))}</td>'
          '<td>${_html(_valueText(f.id, f.left, t))}</td>'
          '<td>${_html(_valueText(f.id, f.right, t))}</td>'
          '<td class="${f.kind.name}">${_html(DiffLabels.kind(f.kind, t))}</td></tr>');
    }
    b.writeln('</tbody></table>');
  }

  /// 集合成员：每个成员一个 `<code>`，用 `<br>` 分隔（与 Markdown 同口径）。
  static String _htmlMembers(
    List<String> members,
    String setId,
    Map<String, String> ruleTitles,
    Translations t,
  ) =>
      members
          .map((m) =>
              '<code>${_html(DiffLabels.member(setId, m, t, ruleTitles: ruleTitles))}</code>')
          .join('<br>');

  static String _card(String num, String label) =>
      '<div class="card"><div class="num">$num</div><div class="label">$label</div></div>';

  static String _html(Object? raw) =>
      const HtmlEscape().convert('${raw ?? ''}');

  // ---------------------------------------------------------------------------
  // 工具
  // ---------------------------------------------------------------------------

  /// 一个字段值在报告里的文本（与界面共用 [DiffLabels.value]）。
  static String _valueText(
    String id,
    FieldValue<Object?> value,
    Translations t,
  ) =>
      DiffLabels.value(id, value, t);

  /// 集合成员单元格：Markdown 表格里不能有裸换行，用 `<br>` 分隔。
  ///
  /// 成员先经 [DiffLabels.member] 换成显示文本（安全集合存的是机器 id），
  /// 再包成行内代码 —— 那条约定由 `diff_report_test.dart` 盯着。
  static String _members(
    List<String> members,
    String setId,
    Map<String, String> ruleTitles,
    Translations t,
  ) =>
      members
          .map((m) =>
              '`${DiffLabels.member(setId, m, t, ruleTitles: ruleTitles)}`')
          .join('<br>');

  /// 转义竖线，避免把表格结构撑破。
  static String _escape(String value) =>
      value.replaceAll('|', r'\|').replaceAll('\n', ' ');

  /// 行内代码块里的值不做转义，但要防住反引号。
  static String _inline(String? value) {
    if (value == null) return '-';
    return '`${value.replaceAll('`', "'")}`';
  }

  static String _platformLabel(PackageAnalysisResult result) =>
      switch (result.platform) {
        // 「Android」是平台名，不是界面文案，因此不进 i18n（与单文件报告一致）。
        PackagePlatform.android => 'Android',
        PackagePlatform.ios => 'iOS (.ipa)',
        PackagePlatform.unknown => '-',
      };

  static String _stem(PackageAnalysisResult result) {
    final base = result.fileName.value ?? 'package';
    return path.basenameWithoutExtension(base);
  }

  static Map<String, dynamic> _side(PackageAnalysisResult result) => {
        'fileName': result.fileName.value,
        'sizeBytes': result.fileSize.value,
        'sha256': result.sha256.value,
        'packageId': result.packageId.value,
        'version': result.version.value,
        'buildNumber': result.buildNumber.value,
      };

  static Map<String, dynamic> _fieldValue(FieldValue<Object?> value) => {
        'status': value.status.name,
        'value': _jsonValue(value.value),
        'source': value.source.name,
        'diagnostic': value.diagnostic,
      };

  /// 把字段值转成 JSON 能编码的东西。
  ///
  /// 枚举直接扔给 `JsonEncoder` 会抛异常（`SignatureVerdict` 就是枚举），
  /// 因此显式降级成 `name` —— 那是稳定标识，与「JSON 保留机器 id」一致。
  static Object? _jsonValue(Object? value) {
    if (value == null) return null;
    if (value is String || value is num || value is bool) return value;
    if (value is Enum) return value.name;
    if (value is List) return [for (final e in value) _jsonValue(e)];
    return '$value';
  }

  static String _reportId(
    PackageAnalysisResult left,
    PackageAnalysisResult right,
    DateTime at,
  ) =>
      '${_sideId(left)}-${_sideId(right)}-${at.toUtc().millisecondsSinceEpoch}';

  /// 一侧的短标识：优先 SHA-256 前 8 位，**没算哈希时退回文件名**。
  ///
  /// 只取哈希会得到 `--1792152000000` 这种没法看的标识 —— 而「设置里关掉了
  /// 哈希计算」是常见情形，不是边角情况。文件名做标识弱一些（不同目录下
  /// 可以有同名文件），但**可读**，且同一份报告里两侧各一个、不会混。
  static String _sideId(PackageAnalysisResult result) {
    final sha = result.sha256.value;
    if (sha != null && sha.isNotEmpty) {
      return sha.length >= 8 ? sha.substring(0, 8) : sha;
    }
    return _stem(result);
  }
}
