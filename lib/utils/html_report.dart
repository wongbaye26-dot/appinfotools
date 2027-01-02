import 'dart:convert';

import '../gen/strings.g.dart';
import 'security_label_text.dart';

/// 自包含 HTML 报告（真实数据，无外部资源、无脚本）。
///
/// 输入是 `AnalysisReport.renderJson` 的同一份结构化报告，因此 HTML 与
/// JSON/Markdown 不会各算一遍结论。只做渲染，不解释、不补数据。
///
/// 交互全部是原生 HTML / CSS：目录锚点、`<details>` 折叠小节、单选按钮 +
/// `:checked ~` 筛选发现项严重度 —— 不依赖脚本，离线、邮件预览或净化器
/// 去掉脚本时仍然可用；打印时目录与筛选条自动隐藏。
class HtmlReport {
  const HtmlReport._();

  /// 共享样式表：单包报告与差异报告（`DiffReport.renderHtml`）用同一套视觉。
  ///
  /// 交互全部是原生 HTML / CSS（目录锚点、`<details>` 折叠、严重度筛选），
  /// 无脚本、无外部资源；打印时目录与筛选条隐藏。
  static const String styleSheet = '''
:root{--ink:#16151b;--muted:#5f5c67;--line:#e5e1d8;--paper:#f4f2ee;--card:#fff;--violet:#6a57f2;--red:#b42318;--amber:#9a5b00;--green:#0b7a57}
*{box-sizing:border-box}body{margin:0;background:var(--paper);color:var(--ink);font:14px/1.6 -apple-system,BlinkMacSystemFont,"Segoe UI","PingFang SC",sans-serif}
main{max-width:1040px;margin:0 auto;padding:40px 28px 64px}
header{border-bottom:2px solid var(--ink);padding-bottom:18px;margin-bottom:24px}
h1{font-size:30px;letter-spacing:-.8px;margin:0 0 6px}h2{font-size:17px;margin:30px 0 10px}
.meta{color:var(--muted);font:12px/1.7 ui-monospace,SFMono-Regular,Menlo,monospace;word-break:break-all}
.cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:10px;margin:18px 0}
.card{background:var(--card);border:1px solid var(--line);border-radius:12px;padding:12px}
.num{font:700 24px/1.1 ui-monospace,monospace}.label{color:var(--muted);font-size:11px}
table{width:100%;border-collapse:collapse;background:var(--card);border:1px solid var(--line);border-radius:12px;overflow:hidden}
th,td{text-align:left;padding:8px 10px;border-bottom:1px solid var(--line);vertical-align:top;font-size:12px}
th{background:#faf9f6;color:var(--muted);font-weight:600}tr:last-child td{border-bottom:0}
code{font:11px/1.5 ui-monospace,monospace;word-break:break-all}
.tag{display:inline-block;border:1px solid var(--line);border-radius:999px;padding:1px 7px;font:10px/1.6 ui-monospace,monospace}
.high{color:var(--red);font-weight:700}.review{color:var(--amber);font-weight:700}.info{color:var(--green)}
.note{color:var(--muted);font-size:12px;margin-top:8px}
.callout{background:#fff7e6;border:1px solid #f0d9a8;border-radius:10px;padding:10px 12px;margin:14px 0;font-size:12px}
.callout strong{display:block;margin-bottom:2px}
.toc{display:flex;flex-wrap:wrap;gap:6px 14px;margin:18px 0 0;padding:10px 12px;background:var(--card);border:1px solid var(--line);border-radius:10px;font-size:12px}
.toc a{color:var(--ink);text-decoration:none;border-bottom:1px dotted var(--line)}
.toc a:hover{color:var(--violet)}
details.section{margin:30px 0 0;scroll-margin-top:12px}
details.section>summary{cursor:pointer;list-style:none;display:flex;align-items:center;gap:8px;margin-bottom:10px}
details.section>summary::-webkit-details-marker{display:none}
details.section>summary::before{content:"▸";color:var(--muted);font-size:12px}
details.section[open]>summary::before{content:"▾"}
details.section>summary h2{margin:0;font-size:17px}
.filter-scope>input{position:absolute;opacity:0;pointer-events:none}
.filters{display:flex;flex-wrap:wrap;gap:6px;margin:0 0 10px}
.filters label{display:inline-block;border:1px solid var(--line);border-radius:999px;padding:2px 10px;font:11px/1.6 ui-monospace,SFMono-Regular,Menlo,monospace;color:var(--muted);background:var(--card);cursor:pointer}
#sev-filter-all:checked~.filters label[for="sev-filter-all"],#sev-filter-high:checked~.filters label[for="sev-filter-high"],#sev-filter-review:checked~.filters label[for="sev-filter-review"],#sev-filter-info:checked~.filters label[for="sev-filter-info"]{border-color:var(--ink);color:var(--ink);font-weight:600}
#sev-filter-high:checked~.findings tbody tr:not([data-sev="high"]),#sev-filter-review:checked~.findings tbody tr:not([data-sev="review"]),#sev-filter-info:checked~.findings tbody tr:not([data-sev="info"]){display:none}
@media print{.toc,.filters{display:none}}
footer{margin-top:36px;border-top:1px solid var(--line);padding-top:12px;color:var(--muted);font-size:11px}
''';

  static String render(
    Map<String, dynamic> data,
    Translations t, {
    String? aiSectionHtml,
  }) {
    final input = _map(data['inputArtifact']);
    final app = _map(data['application']);
    final summary = _map(data['securitySummary']);
    final counts = _map(summary['counts']);
    final findings = _list(data['findings']);
    final capabilitySummary = _list(data['capabilitySummary']);
    final capabilityAggregate = _list(data['capabilityAggregate']);
    final coverage = _map(data['coverage']);
    final network = _map(data['network']);
    final artifacts = _map(_map(data['security'])['artifacts']);
    final graph = _map(_map(data['security'])['loadGraph']);

    final b = StringBuffer();
    b.writeln('<!doctype html>');
    b.writeln('<html lang="${_htmlLang(t)}"><head><meta charset="utf-8">');
    b.writeln(
        '<meta name="viewport" content="width=device-width, initial-scale=1">');
    b.writeln(
        '<title>${_e(app['appName'] ?? input['fileName'] ?? t.html_report.title)}</title>');
    b.writeln('<style>');
    b.writeln(styleSheet);
    b.writeln('</style></head><body><main>');
    b.writeln('<header><div class="meta">${_e(t.html_report.title)}</div>');
    b.writeln(
        '<h1>${_e(app['appName'] ?? input['fileName'] ?? t.html_report.unnamed)}</h1>');
    b.writeln(
        '<div class="meta">${_e(app['packageId'] ?? '—')} · ${_e(app['version'] ?? '—')} · ${_e(_platformLabel(app['platform'], t))}<br>');
    b.writeln(
        '${_e(t.html_report.file)} ${_e(input['fileName'] ?? '—')} · ${_fmtBytes(input['sizeBytes'])}<br>');
    b.writeln('${_e(t.html_report.sha)} ${_e(input['sha256'] ?? '—')}<br>');
    b.writeln(
        '${_e(t.html_report.generated)} ${_e(data['generatedAt'] ?? '—')} · ${_e(t.html_report.schema)} ${_e(data['reportSchemaVersion'])}</div></header>');

    b.writeln('<div class="cards">');
    // 口径与概览页一致：p0/p1 归高危，p2/p3 归待复核，其余算信息。
    // 此前直接读 `counts['high']` / `counts['review']`，而 `counts` 的键是
    // 严重度枚举名（p0..p3 / info / unknown），这两张卡片恒为 0。
    final hasTypedCounts = counts.containsKey('p0') ||
        counts.containsKey('p1') ||
        counts.containsKey('p2') ||
        counts.containsKey('p3') ||
        counts.containsKey('unknown');
    final high = hasTypedCounts
        ? _countOf(counts, const ['p0', 'p1'])
        : _countOf(counts, const ['high']);
    final review = hasTypedCounts
        ? _countOf(counts, const ['p2', 'p3'])
        : _countOf(counts, const ['review']);
    final info = hasTypedCounts
        ? _countOf(counts, const ['info', 'unknown'])
        : _countOf(counts, const ['info']);
    b.writeln(_card(_e(high), _e(t.html_report.stat_high)));
    b.writeln(_card(_e(review), _e(t.html_report.stat_review)));
    b.writeln(_card(_e(info), _e(t.html_report.stat_info)));
    b.writeln(_card(_e(summary['coverageGapCount'] ?? 0),
        _e(t.html_report.stat_coverage_gaps)));
    b.writeln('</div>');
    b.writeln(
        '<div class="note">${_e(summary['includesRuntimeEvidence'] == true ? t.html_report.runtime_note : t.html_report.static_note)}</div>');

    // 加固包：与安全页横幅、Markdown 同一段文案（`AnalysisReport.hardeningBanner`）。
    // 加固包上规则集体沉默，这条提示必须在任何结论之前出现。
    final banner = _map(data['hardeningBannerLocalized']);
    final bannerBody = banner['body'];
    if (bannerBody is String && bannerBody.isNotEmpty) {
      b.writeln('<div class="callout"><strong>${_e(banner['title'] ?? '')}'
          '</strong>${_e(bannerBody)}</div>');
    }

    // 各小节先写进 body，同时收集目录条目；目录插在横幅之后、第一节之前。
    final body = StringBuffer();
    final toc = <(String, String)>[];
    void section(
      String id,
      String title,
      void Function() write, {
      String? tocLabel,
    }) {
      toc.add((id, tocLabel ?? title));
      body.writeln(
          '<details class="section" id="$id" open><summary><h2>${_e(title)}</h2></summary>');
      write();
      body.writeln('</details>');
    }

    if (capabilitySummary.isNotEmpty) {
      section('capability-overview', t.security.capability_overview, () {
        body.writeln(
            '<table><thead><tr><th>${_e(t.security.capability_theme)}</th>'
            '<th>${_e(t.security.capability_count)}</th>'
            '<th>${_e(t.security.capability_rules)}</th></tr></thead><tbody>');
        for (final item in capabilitySummary) {
          final g = _map(item);
          final rules = _list(g['rules']).map(_e).join(', ');
          body.writeln(
              '<tr><td>${_e(g['label'] ?? '')}</td><td>${_e(g['count'] ?? 0)}</td>');
          body.writeln('<td><code>$rules</code></td></tr>');
        }
        body.writeln('</tbody></table>');
        body.writeln('<p class="note">${_e(t.security.capability_hint)}</p>');
      });
    }

    if (capabilityAggregate.isNotEmpty) {
      section('capability-aggregate', t.security.capability_aggregate_title,
          () {
        body.writeln(
            '<table><thead><tr><th>${_e(t.security.capability_column_capability)}</th>'
            '<th>${_e(t.security.capability_column_severity)}</th>'
            '<th>${_e(t.security.capability_count)}</th>'
            '<th>${_e(t.security.capability_rules)}</th></tr></thead><tbody>');
        for (final item in capabilityAggregate) {
          final c = _map(item);
          final rules = _list(c['rules']).map(_e).join(', ');
          body.writeln('<tr><td>${_e(c['label'] ?? '')}</td>'
              '<td>${_e(c['severity'] ?? '')}</td>'
              '<td>${_e(c['count'] ?? 0)}</td>'
              '<td><code>$rules</code></td></tr>');
        }
        body.writeln('</tbody></table>');
        body.writeln(
            '<p class="note">${_e(t.security.capability_aggregate_hint)}</p>');
      });
    }

    section('findings', t.html_report.findings, () {
      if (findings.isEmpty) {
        body.writeln('<p class="note">${_e(t.html_report.no_findings)}</p>');
        return;
      }
      var highCount = 0;
      var reviewCount = 0;
      var infoCount = 0;
      for (final item in findings) {
        final cls = _severityClass('${_map(item)['severity'] ?? ''}');
        if (cls == 'high') {
          highCount++;
        } else if (cls == 'review') {
          reviewCount++;
        } else {
          infoCount++;
        }
      }
      // 严重度筛选：原生单选按钮 + `:checked ~` 选择器，不需要脚本。
      body.writeln('<div class="filter-scope">');
      body.writeln(
          '<input type="radio" name="sev-filter" id="sev-filter-all" checked>');
      if (highCount > 0) {
        body.writeln(
            '<input type="radio" name="sev-filter" id="sev-filter-high">');
      }
      if (reviewCount > 0) {
        body.writeln(
            '<input type="radio" name="sev-filter" id="sev-filter-review">');
      }
      if (infoCount > 0) {
        body.writeln(
            '<input type="radio" name="sev-filter" id="sev-filter-info">');
      }
      body.write('<div class="filters">');
      body.write(
          '<label for="sev-filter-all">${_e(t.html_report.filter_all)} (${findings.length})</label>');
      if (highCount > 0) {
        body.write(
            '<label for="sev-filter-high">${_e(t.html_report.stat_high)} ($highCount)</label>');
      }
      if (reviewCount > 0) {
        body.write(
            '<label for="sev-filter-review">${_e(t.html_report.stat_review)} ($reviewCount)</label>');
      }
      if (infoCount > 0) {
        body.write(
            '<label for="sev-filter-info">${_e(t.html_report.stat_info)} ($infoCount)</label>');
      }
      body.writeln('</div>');
      body.writeln(
          '<table class="findings"><thead><tr><th>${_e(t.html_report.col_severity)}</th>'
          '<th>${_e(t.html_report.col_rule)}</th>'
          '<th>${_e(t.html_report.col_finding)}</th>'
          '<th>${_e(t.html_report.col_evidence)}</th></tr></thead><tbody>');
      for (final item in findings) {
        final f = _map(item);
        final sev = '${f['severity'] ?? ''}';
        final sevClass = _severityClass(sev);
        body.writeln('<tr data-sev="$sevClass"><td class="$sevClass">'
            '${_e(SecurityLabelText.severityByName(sev))}</td>');
        final confidence = SecurityLabelText.confidenceByName(
          '${f['confidence'] ?? ''}',
          t,
        );
        body.writeln(
            '<td><code>${_e(f['ruleId'] ?? '—')}</code><br><span class="tag">${_e(confidence)}</span></td>');
        body.write('<td>${_e(f['findingLocalized'] ?? f['finding'] ?? '')}');
        final rec = f['recommendationLocalized'] ?? f['recommendation'];
        if (rec != null && '$rec'.isNotEmpty) {
          body.write('<br><span class="note">'
              '${_e(t.report.label_recommendation)}: ${_e(rec)}</span>');
        }
        final verification = f['verificationLocalized'];
        if (verification != null && '$verification'.isNotEmpty) {
          body.write('<br><span class="note">'
              '${_e(t.security.verify.title)}: ${_e(verification)}</span>');
        }
        final limitation = f['limitationLocalized'] ?? f['limitation'];
        if (limitation != null && '$limitation'.isNotEmpty) {
          body.write('<br><span class="note">'
              '${_e(t.report.label_limitation)}: ${_e(limitation)}</span>');
        }
        body.writeln('</td>');
        body.writeln('<td>${_evidenceList(f['evidence'], t)}</td></tr>');
      }
      body.writeln('</tbody></table>');
      body.writeln('</div>');
    });

    section('coverage', t.html_report.coverage, () {
      final entries = _list(coverage['entries']);
      if (entries.isEmpty) {
        body.writeln('<p class="note">${_e(t.html_report.no_coverage)}</p>');
      } else {
        body.writeln(
            '<table><thead><tr><th>${_e(t.html_report.col_dimension)}</th>'
            '<th>${_e(t.html_report.col_status)}</th>'
            '<th>${_e(t.html_report.col_coverage)}</th>'
            '<th>${_e(t.html_report.col_note)}</th></tr></thead><tbody>');
        for (final item in entries) {
          final c = _map(item);
          final dimension = c['dimensionLocalized'] ?? c['id'] ?? '';
          final status = c['statusLocalized'] ?? c['status'] ?? '';
          final note = c['noteLocalized'] ?? c['note'] ?? '';
          body.writeln('<tr><td>${_e(dimension)}</td><td>${_e(status)}</td>');
          body.writeln(
              '<td>${_e(_ratioText(c))}</td><td>${_e(note)}</td></tr>');
        }
        body.writeln('</tbody></table>');
      }
    });

    final limitations = _list(coverage['limitationsLocalized']);
    if (limitations.isNotEmpty) {
      section('limitations', t.security.limitations, () {
        body.writeln('<ul>');
        for (final item in limitations) {
          body.writeln('<li>${_e(item)}</li>');
        }
        body.writeln('</ul>');
      });
    }

    section('network', t.html_report.network, () {
      final clues = _list(network['clues']);
      final derivedClues = _list(network['derivedClues']);
      if (clues.isEmpty && derivedClues.isEmpty) {
        body.writeln('<p class="note">${_e(t.html_report.no_network)}</p>');
      } else {
        if (clues.isNotEmpty) {
          body.writeln(
              '<table><thead><tr><th>${_e(t.html_report.col_type)}</th>'
              '<th>${_e(t.html_report.col_value)}</th>'
              '<th>${_e(t.html_report.col_source)}</th></tr></thead><tbody>');
          for (final item in clues) {
            final c = _map(item);
            final type = c['typeLocalized'] ?? c['type'] ?? '';
            body.writeln('<tr><td><span class="tag">${_e(type)}</span></td>');
            body.writeln(
                '<td><code>${_e(c['value'] ?? '')}</code></td><td><code>${_e(c['sourcePath'] ?? '—')}</code></td></tr>');
          }
          body.writeln(
              '</tbody></table><div class="note">${_e(t.html_report.network_limitation)}</div>');
        }
        if (derivedClues.isNotEmpty) {
          body.writeln(
              '<h3>${_e(t.security.network_derived_title(count: derivedClues.length))}</h3>');
          body.writeln(
              '<div class="note">${_e(t.security.network_derived_note)}</div>');
          body.writeln(
              '<table><thead><tr><th>${_e(t.html_report.col_type)}</th>'
              '<th>${_e(t.html_report.col_value)}</th>'
              '<th>${_e(t.html_report.col_encoding)}</th>'
              '<th>${_e(t.html_report.col_source)}</th></tr></thead><tbody>');
          for (final item in derivedClues) {
            final c = _map(item);
            final type = c['typeLocalized'] ?? c['type'] ?? '';
            final encoding = c['encodingLocalized'] ?? c['encoding'] ?? '';
            body.writeln('<tr><td><span class="tag">${_e(type)}</span></td>');
            body.writeln(
                '<td><code>${_e(c['value'] ?? '')}</code></td><td>${_e(encoding)}</td>');
            body.writeln(
                '<td><code>${_e(c['sourcePath'] ?? '—')}</code></td></tr>');
          }
          body.writeln('</tbody></table>');
        }
      }
    });

    section('structure', t.html_report.structure, () {
      final inv = _map(artifacts);
      final g = _map(graph);
      body.writeln('<div class="cards">');
      body.writeln(_card(
          _e(inv['totalEntries'] ?? 0), _e(t.html_report.stat_zip_entries)));
      body.writeln(_card(_e(inv['inventoriedEntries'] ?? 0),
          _e(t.html_report.stat_security_artifacts)));
      body.writeln(_card(
          _e(_list(g['nodes']).length), _e(t.html_report.stat_load_nodes)));
      body.writeln(_card(
          _e(_list(g['edges']).length), _e(t.html_report.stat_load_edges)));
      body.writeln('</div>');
    });

    if (toc.isNotEmpty) {
      b.writeln(
          '<nav class="toc">${toc.map((entry) => '<a href="#${entry.$1}">${_e(entry.$2)}</a>').join()}</nav>');
    }
    b.write(body);
    b.writeln('<footer>${_e(t.html_report.footer)}</footer>');
    if (aiSectionHtml != null && aiSectionHtml.trim().isNotEmpty) {
      b.writeln(aiSectionHtml);
    }
    b.writeln('</main></body></html>');
    return b.toString();
  }

  /// 平台列：JSON 里是枚举名（`android` / `ios`），报告里给人读成
  /// `Android` / `iOS`（与详情页同一份 `file_info.platform_*` 文案）。
  /// 未知值原样保留，不猜。
  static String _platformLabel(Object? raw, Translations t) {
    if (raw == null) return '—';
    final key = '$raw';
    return switch (key) {
      'android' => t.file_info.platform_android,
      'ios' => t.file_info.platform_ios,
      _ => key,
    };
  }

  static String _card(String num, String label) =>
      '<div class="card"><div class="num">$num</div><div class="label">$label</div></div>';

  /// `<html lang>` 跟着语言包走（`zh-CN` / `zh-HK` / `zh-TW` / `en` / `ja` / `ko`）。
  /// 此前固定 `zh-CN`：英文导出的屏幕阅读器与断词仍按中文处理。
  static String _htmlLang(Translations t) => t.$meta.locale.languageTag;

  static int _countOf(Map<String, dynamic> counts, List<String> keys) {
    var sum = 0;
    for (final key in keys) {
      final value = counts[key];
      if (value is num) sum += value.toInt();
    }
    return sum;
  }

  /// 严重度在表格里的颜色分组，与 CSS 里的 `.high` / `.review` / `.info` 对齐。
  /// 此前直接拿枚举名当 class（`p1`），三条样式规则从未命中。
  static String _severityClass(String severity) => switch (severity) {
        'p0' || 'p1' || 'high' => 'high',
        'p2' || 'p3' || 'review' => 'review',
        _ => 'info',
      };

  /// 覆盖量：优先用 `CoverageEntry.ratioText`（与 Markdown 同口径），
  /// 无法量化时显示 `—` —— 此前 `covered ?? 0` 会把「没量化」写成 `0 / —`。
  static String _ratioText(Map<String, dynamic> c) {
    final ratio = c['ratioText'];
    if (ratio is String && ratio.isNotEmpty) return ratio;
    final covered = c['covered'];
    final limit = c['limit'];
    if (covered != null && limit != null && limit != 0) {
      return '$covered / $limit';
    }
    return '—';
  }

  static String _evidenceList(Object? raw, Translations t) {
    final list = _list(raw);
    if (list.isEmpty) {
      return '<span class="note">${_e(t.html_report.no_evidence)}</span>';
    }
    final b = StringBuffer();
    for (final item in list.take(6)) {
      final e = _map(item);
      final source = e['sourceLocalized'] ?? e['source'] ?? '';
      b.write('<div><code>${_e(source)}</code> ');
      b.write('<code>${_e(e['location'] ?? '')}</code>');
      final detail = e['detail'];
      if (detail != null && '$detail'.isNotEmpty) {
        b.write('<br><span class="note">${_e(detail)}</span>');
      }
      b.write('</div>');
    }
    if (list.length > 6) {
      b.write(
          '<div class="note">${_e(t.html_report.more_evidence(count: list.length - 6))}</div>');
    }
    return b.toString();
  }

  static String _fmtBytes(Object? raw) {
    final n = raw is num ? raw.toInt() : int.tryParse('$raw') ?? 0;
    if (n <= 0) return '—';
    if (n >= 1024 * 1024) return '${(n / 1024 / 1024).toStringAsFixed(1)} MB';
    if (n >= 1024) return '${(n / 1024).toStringAsFixed(1)} KB';
    return '$n B';
  }

  static Map<String, dynamic> _map(Object? raw) =>
      raw is Map ? raw.cast<String, dynamic>() : const {};

  static List<Object?> _list(Object? raw) => raw is List ? raw : const [];

  static String _e(Object? raw) => const HtmlEscape().convert('${raw ?? ''}');
}
