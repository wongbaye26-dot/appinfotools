// 自包含 HTML 报告（CLI `--format html`）。
//
// 为什么要有它：GUI 能导出 HTML、CLI 没有，是 `docs/contracts/cli-report-alignment.md`
// 里明确记录过的分叉。补上之后，同一份报告在 CI/服务器上也能产出可读页面。
//
// 三条约束：
// 1. 单文件、无外链（样式内联），拿到就能打开；
// 2. 所有来自安装包的文本必须转义 —— 包名、标签、证据摘录都是不可信输入；
// 3. 只渲染报告里已有的字段，不重新计算判定（避免与引擎得出两套结论）。

import 'report_v14.dart';

abstract final class ReportHtml {
  /// 把 CLI 的原始结果渲染成 HTML。内部先走 GUI 对齐，字段名与 v16 契约一致。
  static String fromCliJson(Map<String, dynamic> cliJson) {
    final report = buildGuiAlignedReport(cliJson);
    return render(report);
  }

  /// 渲染一份已经是 GUI 对齐形状的报告。
  static String render(Map<String, dynamic> report) {
    final application = _map(report['application']);
    final input = _map(report['inputArtifact']);
    final security = _map(report['security']);
    final findings = _list(report['findings']);
    final coverage = _map(report['coverage']);
    final limitations = _list(report['limitations']);
    final libraries = _map(report['libraries']);
    final secrets = _list(report['secrets']);
    final permissions = _list(report['permissions']);
    final vulnerabilities = _list(report['vulnerabilities']);

    final title =
        _string(application['appName']) ??
        _string(input['fileName']) ??
        'AppInfoTool report';
    final version = _string(application['version']);
    final packageId = _string(application['packageId']);
    final schema = report['reportSchemaVersion'] ?? '?';

    final severityCounts = <String, int>{};
    for (final finding in findings) {
      final severity = _string(_map(finding)['severity']) ?? 'unknown';
      severityCounts[severity] = (severityCounts[severity] ?? 0) + 1;
    }

    final buffer = StringBuffer()
      ..writeln('<!doctype html>')
      ..writeln('<html lang="en"><head><meta charset="utf-8">')
      ..writeln(
        '<meta name="viewport" content="width=device-width, initial-scale=1">',
      )
      ..writeln('<title>${_escape(title)} — AppInfoTool</title>')
      ..writeln('<style>$_css</style></head><body>')
      ..writeln(
        '<header><div class="kicker">AppInfoTool · static analysis report</div>',
      )
      ..writeln('<h1>${_escape(title)}</h1>')
      ..writeln(
        '<p class="meta">${_escape([if (packageId != null) packageId, if (version != null) 'v$version', 'schema v$schema'].join(' · '))}</p></header>',
      )
      ..writeln('<main>');

    // 概览卡片
    buffer.writeln('<section class="cards">');
    for (final entry
        in severityCounts.entries.toList()
          ..sort((a, b) => a.key.compareTo(b.key))) {
      buffer.writeln(
        '<div class="card"><div class="num">${entry.value}</div>'
        '<div class="label">${_escape(entry.key)}</div></div>',
      );
    }
    buffer
      ..writeln(
        '<div class="card"><div class="num">${findings.length}</div>'
        '<div class="label">findings</div></div>',
      )
      ..writeln(
        '<div class="card"><div class="num">${libraries.isEmpty ? '—' : _componentCount(libraries)}</div>'
        '<div class="label">components</div></div>',
      )
      ..writeln(
        '<div class="card"><div class="num">${secrets.length}</div>'
        '<div class="label">secrets</div></div>',
      )
      ..writeln('</section>');

    // 产物与解析范围
    final artifactRows = <(String, String)>[
      ('File', _string(input['fileName']) ?? '—'),
      (
        'Size',
        input['sizeBytes'] == null
            ? '—'
            : _formatBytes(input['sizeBytes'] as int),
      ),
      ('SHA-256', _string(input['sha256']) ?? '—'),
      ('Platform', _string(input['platform']) ?? '—'),
      ('Archive type', _string(input['archiveType']) ?? '—'),
      ('minSdk', _string(application['minSdk']) ?? '—'),
      ('targetSdk', _string(application['targetSdk']) ?? '—'),
      ('compileSdk', _string(application['compileSdk']) ?? '—'),
      (
        'Debuggable',
        application['debuggable'] == null
            ? '—'
            : (application['debuggable'] == true ? 'yes' : 'no'),
      ),
    ];
    buffer.writeln('<h2>Artifact</h2><table><tbody>');
    for (final (label, value) in artifactRows) {
      buffer.writeln(
        '<tr><th>${_escape(label)}</th><td class="mono">${_escape(value)}</td></tr>',
      );
    }
    buffer.writeln('</tbody></table>');

    // 权限：只列清单，不重复风险判定（HTML 不是分析页）。
    buffer.writeln('<h2>Permissions (${permissions.length})</h2>');
    if (permissions.isEmpty) {
      buffer.writeln('<p class="empty">No permissions declared.</p>');
    } else {
      buffer.writeln('<table><tbody>');
      for (final permission in permissions) {
        buffer.writeln(
          '<tr><td class="mono">${_escape(_string(permission) ?? '—')}</td></tr>',
        );
      }
      buffer.writeln('</tbody></table>');
    }

    // 组件清单（SBOM）：按 native / components / dex 分组。
    final libraryGroups = <(String, List<dynamic>)>[
      ('Native', _list(libraries['native'])),
      ('Components', _list(libraries['components'])),
      ('DEX', _list(libraries['dex'])),
    ];
    final libraryTotal = libraryGroups.fold<int>(
      0,
      (sum, group) => sum + group.$2.length,
    );
    if (libraryTotal > 0) {
      buffer.writeln(
        '<h2>Components ($libraryTotal)</h2>'
        '<table><thead><tr><th>Group</th><th>Component</th>'
        '<th>Hits</th><th>Rule</th></tr></thead><tbody>',
      );
      for (final (group, items) in libraryGroups) {
        for (final raw in items) {
          final item = _map(raw);
          buffer.writeln(
            '<tr><td>${_escape(group)}</td>'
            '<td>${_escape(_string(item['label']) ?? '—')}</td>'
            '<td>${_escape(_string(item['count']) ?? '—')}</td>'
            '<td class="mono">${_escape(_string(item['ruleId']) ?? '—')}</td></tr>',
          );
        }
      }
      buffer.writeln('</tbody></table>');
    }

    // 离线漏洞匹配：只有传了 --vuln 才会出现。
    if (vulnerabilities.isNotEmpty) {
      buffer.writeln(
        '<h2>Vulnerabilities (${vulnerabilities.length})</h2>'
        '<table><thead><tr><th>Severity</th><th>ID</th>'
        '<th>CVSS</th><th>Component</th><th>Summary</th></tr></thead><tbody>',
      );
      for (final raw in vulnerabilities) {
        final hit = _map(raw);
        final score = hit['cvssScore'];
        final vector = _string(hit['cvssVector']);
        final cvss = [
          if (score is num) score.toStringAsFixed(1),
          if (vector != null) vector,
        ].join(' · ');
        buffer.writeln(
          '<tr><td>${_escape(_string(hit['severity']) ?? '—')}</td>'
          '<td class="mono">${_escape(_string(hit['id']) ?? '—')}</td>'
          '<td class="mono">${_escape(cvss.isEmpty ? '—' : cvss)}</td>'
          '<td class="mono">${_escape(_string(hit['coordinate']) ?? '—')}</td>'
          '<td>${_escape(_string(hit['summary']) ?? '—')}</td></tr>',
        );
      }
      buffer.writeln('</tbody></table>');
    }

    // 发现项
    buffer.writeln('<h2>Findings</h2>');
    if (findings.isEmpty) {
      buffer.writeln('<p class="empty">No findings in this report.</p>');
    } else {
      buffer.writeln(
        '<table><thead><tr><th>Rule</th><th>Category</th>'
        '<th>Severity</th><th>Confidence</th><th>Finding</th><th>Evidence</th></tr></thead><tbody>',
      );
      for (final raw in findings) {
        final finding = _map(raw);
        final evidence = _list(finding['evidence']);
        buffer.writeln(
          '<tr>'
          '<td class="mono">${_escape(_string(finding['ruleId']) ?? '—')}</td>'
          '<td>${_escape(_string(finding['category']) ?? '—')}</td>'
          '<td>${_escape(_string(finding['severity']) ?? '—')}</td>'
          '<td>${_escape(_string(finding['confidence']) ?? '—')}</td>'
          '<td>${_escape(_string(finding['finding']) ?? _string(finding['messageCode']) ?? '—')}</td>'
          '<td>${evidence.length}</td>'
          '</tr>',
        );
        for (final item in evidence) {
          final ev = _map(item);
          buffer.writeln(
            '<tr class="evidence"><td></td><td colspan="5">'
            '<span class="mono">${_escape(_string(ev['source']) ?? '—')}</span> · '
            '${_escape(_string(ev['location']) ?? '—')}<br>'
            '<span class="detail">${_escape(_string(ev['detail']) ?? '')}</span>'
            '</td></tr>',
          );
        }
      }
      buffer.writeln('</tbody></table>');
    }

    // 覆盖与限制
    final entries = _list(coverage['entries']);
    buffer.writeln('<h2>Coverage</h2>');
    if (entries.isEmpty) {
      buffer.writeln('<p class="empty">Coverage was not recorded.</p>');
    } else {
      buffer.writeln(
        '<table><thead><tr><th>Dimension</th><th>Status</th>'
        '<th>Covered</th><th>Limit</th></tr></thead><tbody>',
      );
      for (final raw in entries) {
        final entry = _map(raw);
        buffer.writeln(
          '<tr><td class="mono">${_escape(_string(entry['id']) ?? '—')}</td>'
          '<td>${_escape(_string(entry['status']) ?? '—')}</td>'
          '<td>${_escape(_string(entry['covered']) ?? '—')}</td>'
          '<td>${_escape(_string(entry['limit']) ?? '—')}</td></tr>',
        );
      }
      buffer.writeln('</tbody></table>');
    }

    buffer.writeln('<h2>Limitations</h2>');
    if (limitations.isEmpty) {
      buffer.writeln('<p class="empty">None recorded.</p>');
    } else {
      buffer.writeln('<ul>');
      for (final raw in limitations) {
        final limitation = _map(raw);
        final code = _string(limitation['code']) ?? '—';
        final text = _string(limitation['text']);
        buffer.writeln(
          '<li><span class="mono">${_escape(code)}</span>'
          '${text == null ? '' : ' — ${_escape(text)}'}</li>',
        );
      }
      buffer.writeln('</ul>');
    }

    if (secrets.isNotEmpty) {
      buffer.writeln(
        '<h2>Secrets</h2><table><thead><tr><th>Kind</th>'
        '<th>Confidence</th><th>Redacted value</th><th>Location</th></tr></thead><tbody>',
      );
      for (final raw in secrets) {
        final secret = _map(raw);
        buffer.writeln(
          '<tr><td>${_escape(_string(secret['kind']) ?? '—')}</td>'
          '<td>${_escape(_string(secret['confidence']) ?? '—')}</td>'
          '<td class="mono">${_escape(_string(secret['redactedValue']) ?? '—')}</td>'
          '<td class="mono">${_escape(_string(secret['location']) ?? '—')}</td></tr>',
        );
      }
      buffer.writeln('</tbody></table>');
    }

    if (security.isNotEmpty) {
      buffer.writeln(
        '<p class="meta">Security evidence pool: '
        '${_list(security['evidence']).length} entries.</p>',
      );
    }

    buffer
      ..writeln('</main>')
      ..writeln(
        '<footer>Generated by AppInfoTool CLI · same schema as the GUI report '
        '· static analysis only, no runtime execution.</footer>',
      )
      ..writeln('</body></html>');
    return buffer.toString();
  }

  /// 人类可读的字节数。报告里不写科学计数法，导出给非工程读者看。
  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  static String _componentCount(Map<String, dynamic> libraries) {
    final groups = ['native', 'components', 'dex'];
    var total = 0;
    for (final group in groups) {
      final value = libraries[group];
      if (value is List) total += value.length;
    }
    return total.toString();
  }

  static Map<String, dynamic> _map(Object? value) =>
      value is Map<String, dynamic> ? value : const {};

  static List<dynamic> _list(Object? value) => value is List ? value : const [];

  static String? _string(Object? value) => value == null ? null : '$value';

  static String _escape(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&#39;');

  static const _css = '''
:root{color-scheme:light}
*{box-sizing:border-box}
body{margin:0;padding:48px 24px;font:14px/1.6 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif;background:#f6f5f2;color:#1d1c1a}
header,main,footer{max-width:1080px;margin:0 auto}
.kicker{font:600 10px/1.4 ui-monospace,SFMono-Regular,Menlo,monospace;letter-spacing:.16em;text-transform:uppercase;color:#7a766f}
h1{font-size:30px;margin:6px 0 4px;letter-spacing:-.02em}
h2{font-size:16px;margin:36px 0 12px}
.meta{color:#6b675f;font-size:12px;margin:0 0 8px}
.cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(140px,1fr));gap:12px;margin-top:24px}
.card{background:#fff;border:1px solid #e6e2da;border-radius:14px;padding:16px}
.num{font-size:26px;font-weight:700;letter-spacing:-.03em}
.label{font-size:11px;color:#6b675f;text-transform:uppercase;letter-spacing:.1em}
table{width:100%;border-collapse:collapse;background:#fff;border:1px solid #e6e2da;border-radius:12px;overflow:hidden}
th{text-align:left;font-size:11px;text-transform:uppercase;letter-spacing:.08em;color:#6b675f;padding:10px 12px;background:#faf9f6;border-bottom:1px solid #e6e2da}
td{padding:10px 12px;border-bottom:1px solid #f0ece4;vertical-align:top}
tr.evidence td{border-bottom:1px solid #f0ece4;background:#fbfaf8;font-size:12px;color:#4c4842}
.mono{font-family:ui-monospace,SFMono-Regular,Menlo,monospace;font-size:12px}
.detail{color:#6b675f}
.empty{color:#6b675f;font-style:italic}
ul{padding-left:20px}
li{margin:4px 0}
footer{margin-top:40px;color:#7a766f;font-size:11px}
''';
}
