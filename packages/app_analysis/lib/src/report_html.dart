// 自包含 HTML 报告（CLI `--format html`）。
//
// 与 GUI 导出的 `lib/utils/html_report.dart` **同一套章节与口径**，只是文案
// 固定英文（CLI 不依赖 Flutter / slang，常驻 CI，输出必须稳定可检索）：
//
// - 头部信息、统计卡片分组（p0+p1 高危 / p2+p3 待复核 / 其余信息 / 覆盖缺口）、
//   发现项表格列（Severity / Rule / Finding / Evidence）、覆盖表列
//   （Dimension / Status / Covered / limit / Note）、局限 / 能力视图 / 网络线索 /
//   结构证据小节的标记与 GUI 英文导出逐字节一致；
// - 交互与 GUI 相同：目录锚点、`<details>` 折叠小节、原生单选按钮筛选严重度，
//   不需要脚本；
// - CLI 独有的数据（权限、组件清单、漏洞匹配、敏感信息、Artifact 附加字段）
//   在共享小节之后追加；GUI 报告里没有这些分节。
//
// 三条约束：
// 1. 单文件、无外链（样式内联），拿到就能打开；
// 2. 所有来自安装包的文本必须转义 —— 包名、标签、证据摘录都是不可信输入；
// 3. 只渲染报告里已有的字段，不重新计算判定；CLI 没有产出的分节
//    （network / artifacts / loadGraph / 能力视图 / 加固横幅）在数据里不存在时
//    整节不渲染，不拿空表假装「查过但没有」。

import 'dart:convert';

import 'report_v14.dart';

abstract final class ReportHtml {
  /// 把 CLI 的原始结果渲染成 HTML。内部先走 GUI 对齐，字段名与 v16 契约一致。
  static String fromCliJson(Map<String, dynamic> cliJson) {
    final report = buildGuiAlignedReport(cliJson);
    return render(report);
  }

  /// 渲染一份已经是 GUI 对齐形状的报告（英文固定文案）。
  static String render(Map<String, dynamic> report) {
    final input = _map(report['inputArtifact']);
    final app = _map(report['application']);
    final summary = _map(report['securitySummary']);
    final findings = _list(report['findings']);
    final coverage = _map(report['coverage']);
    final network = _map(report['network']);
    final security = _map(report['security']);
    final artifacts = _map(security['artifacts']);
    final graph = _map(security['loadGraph']);
    final capabilitySummary = _list(report['capabilitySummary']);
    final capabilityAggregate = _list(report['capabilityAggregate']);

    // 口径与 GUI 一致：p0/p1 归高危，p2/p3 归待复核，其余算信息。
    // CLI 对齐报告带的是 `security.severityCounts`（枚举名）；旧输入可能只有
    // `high` / `review` / `info` 这类分组键，保留同一条回退。
    final counts = _severityCounts(summary, security, findings);
    final hasTypedCounts =
        counts.containsKey('p0') ||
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
    // 与 `AnalysisCoverage.gaps.length` 同判据：partial / notCovered /
    // notScanned / failed 算缺口，covered 与 notApplicable 不算。
    final gapCount = summary['coverageGapCount'] is num
        ? (summary['coverageGapCount'] as num).toInt()
        : _gapCount(coverage);

    final b = StringBuffer();
    b.writeln('<!doctype html>');
    b.writeln('<html lang="en"><head><meta charset="utf-8">');
    b.writeln(
      '<meta name="viewport" content="width=device-width, initial-scale=1">',
    );
    b.writeln(
      '<title>${_e(app['appName'] ?? input['fileName'] ?? 'AppInfoTool · Static Inspection Report')}</title>',
    );
    b.writeln('<style>');
    b.writeln(_css);
    b.writeln('</style></head><body><main>');
    b.writeln(
      '<header><div class="meta">AppInfoTool · Static Inspection Report</div>',
    );
    b.writeln(
      '<h1>${_e(app['appName'] ?? input['fileName'] ?? 'Unnamed package')}</h1>',
    );
    final platform = _platformLabel(app['platform'] ?? input['platform']);
    b.writeln(
      '<div class="meta">${_e(app['packageId'] ?? '—')} · ${_e(app['version'] ?? '—')} · ${_e(platform)}<br>',
    );
    b.writeln(
      'FILE ${_e(input['fileName'] ?? '—')} · ${_fmtBytes(input['sizeBytes'])}<br>',
    );
    b.writeln('SHA-256 ${_e(input['sha256'] ?? '—')}<br>');
    b.writeln(
      'GENERATED ${_e(report['generatedAt'] ?? '—')} · SCHEMA ${_e(report['reportSchemaVersion'])}</div></header>',
    );

    b.writeln('<div class="cards">');
    b.writeln(_card(_e(high), 'HIGH'));
    b.writeln(_card(_e(review), 'REVIEW'));
    b.writeln(_card(_e(info), 'INFO'));
    b.writeln(_card(_e(gapCount), 'COVERAGE GAPS'));
    b.writeln('</div>');
    b.writeln(
      '<div class="note">${_e(summary['includesRuntimeEvidence'] == true ? 'Includes runtime evidence.' : 'Static evidence only. The sample was not executed and no network access was performed.')}</div>',
    );

    // 加固包：与安全页横幅、Markdown、GUI HTML 同一段文案。CLI 目前不产出
    // `hardeningBannerLocalized`，字段不存在时整段不渲染。
    final banner = _map(report['hardeningBannerLocalized']);
    final bannerBody = banner['body'];
    if (bannerBody is String && bannerBody.isNotEmpty) {
      b.writeln(
        '<div class="callout"><strong>${_e(banner['title'] ?? '')}'
        '</strong>${_e(bannerBody)}</div>',
      );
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
        '<details class="section" id="$id" open><summary><h2>${_e(title)}</h2></summary>',
      );
      write();
      body.writeln('</details>');
    }

    if (capabilitySummary.isNotEmpty) {
      section('capability-overview', 'Capability overview', () {
        body.writeln(
          '<table><thead><tr><th>Theme</th>'
          '<th>Findings</th>'
          '<th>Rules</th></tr></thead><tbody>',
        );
        for (final item in capabilitySummary) {
          final g = _map(item);
          final rules = _list(g['rules']).map(_e).join(', ');
          body.writeln(
            '<tr><td>${_e(g['label'] ?? '')}</td><td>${_e(g['count'] ?? 0)}</td>',
          );
          body.writeln('<td><code>$rules</code></td></tr>');
        }
        body.writeln('</tbody></table>');
        body.writeln(
          '<p class="note">${_e('Grouped by detection theme (the `category` the engine assigns to each finding). A theme with more findings is not automatically worse - severity still decides that; this table answers "in which directions is this app called out most".')}</p>',
        );
      });
    }

    if (capabilityAggregate.isNotEmpty) {
      section('capability-aggregate', 'Capability aggregation', () {
        body.writeln(
          '<table><thead><tr><th>Capability</th>'
          '<th>Highest severity</th>'
          '<th>Findings</th>'
          '<th>Rules</th></tr></thead><tbody>',
        );
        for (final item in capabilityAggregate) {
          final c = _map(item);
          final rules = _list(c['rules']).map(_e).join(', ');
          body.writeln(
            '<tr><td>${_e(c['label'] ?? '')}</td>'
            '<td>${_e(c['severity'] ?? '')}</td>'
            '<td>${_e(c['count'] ?? 0)}</td>'
            '<td><code>$rules</code></td></tr>',
          );
        }
        body.writeln('</tbody></table>');
        body.writeln(
          '<p class="note">${_e('Groups findings from different themes by the capability they involve (accessibility, clipboard, photos, upload, ...). The same capability may be named by several rules; it is merged into one row here. Having a capability does not mean it is abused - severity still comes from the individual findings.')}</p>',
        );
      });
    }

    section('findings', 'Findings', () {
      if (findings.isEmpty) {
        body.writeln(
          '<p class="note">No structured findings in this analysis.</p>',
        );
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
        '<input type="radio" name="sev-filter" id="sev-filter-all" checked>',
      );
      if (highCount > 0) {
        body.writeln(
          '<input type="radio" name="sev-filter" id="sev-filter-high">',
        );
      }
      if (reviewCount > 0) {
        body.writeln(
          '<input type="radio" name="sev-filter" id="sev-filter-review">',
        );
      }
      if (infoCount > 0) {
        body.writeln(
          '<input type="radio" name="sev-filter" id="sev-filter-info">',
        );
      }
      body.write('<div class="filters">');
      body.write(
        '<label for="sev-filter-all">${_e('All')} (${findings.length})</label>',
      );
      if (highCount > 0) {
        body.write(
          '<label for="sev-filter-high">${_e('HIGH')} ($highCount)</label>',
        );
      }
      if (reviewCount > 0) {
        body.write(
          '<label for="sev-filter-review">${_e('REVIEW')} ($reviewCount)</label>',
        );
      }
      if (infoCount > 0) {
        body.write(
          '<label for="sev-filter-info">${_e('INFO')} ($infoCount)</label>',
        );
      }
      body.writeln('</div>');
      body.writeln(
        '<table class="findings"><thead><tr><th>Severity</th>'
        '<th>Rule</th>'
        '<th>Finding</th>'
        '<th>Evidence</th></tr></thead><tbody>',
      );
      for (final item in findings) {
        final f = _map(item);
        final sev = '${f['severity'] ?? ''}';
        final sevClass = _severityClass(sev);
        body.writeln(
          '<tr data-sev="$sevClass"><td class="$sevClass">'
          '${_e(_severityLabel(sev))}</td>',
        );
        final confidence = _confidenceLabel('${f['confidence'] ?? ''}');
        body.writeln(
          '<td><code>${_e(f['ruleId'] ?? '—')}</code><br><span class="tag">${_e(confidence)}</span></td>',
        );
        body.write('<td>${_e(f['findingLocalized'] ?? f['finding'] ?? '')}');
        final rec = f['recommendationLocalized'] ?? f['recommendation'];
        if (rec != null && '$rec'.isNotEmpty) {
          body.write(
            '<br><span class="note">'
            'Recommendation: ${_e(rec)}</span>',
          );
        }
        final verification = f['verificationLocalized'];
        if (verification != null && '$verification'.isNotEmpty) {
          body.write(
            '<br><span class="note">'
            'How to verify: ${_e(verification)}</span>',
          );
        }
        final limitation = f['limitationLocalized'] ?? f['limitation'];
        if (limitation != null && '$limitation'.isNotEmpty) {
          body.write(
            '<br><span class="note">'
            'Limitation: ${_e(limitation)}</span>',
          );
        }
        body.writeln('</td>');
        body.writeln('<td>${_evidenceList(f['evidence'])}</td></tr>');
      }
      body.writeln('</tbody></table>');
      body.writeln('</div>');
    });

    section('coverage', 'Coverage', () {
      final entries = _list(coverage['entries']);
      if (entries.isEmpty) {
        body.writeln('<p class="note">No coverage records.</p>');
      } else {
        body.writeln(
          '<table><thead><tr><th>Dimension</th>'
          '<th>Status</th>'
          '<th>${_e('Covered / limit')}</th>'
          '<th>Note</th></tr></thead><tbody>',
        );
        for (final item in entries) {
          final c = _map(item);
          final dimension = c['dimensionLocalized'] ?? c['id'] ?? '';
          final status =
              c['statusLocalized'] ??
              _coverageStatusLabel('${c['status'] ?? ''}');
          final note = c['noteLocalized'] ?? c['note'] ?? '';
          body.writeln('<tr><td>${_e(dimension)}</td><td>${_e(status)}</td>');
          body.writeln(
            '<td>${_e(_ratioText(c))}</td><td>${_e(note)}</td></tr>',
          );
        }
        body.writeln('</tbody></table>');
      }
    });

    // 局限：GUI 渲染副本用 `coverage.limitationsLocalized`（本地化句子）；
    // CLI 对齐报告把局限放在顶层 `limitations`（code + 英文 text）。
    final localizedLimitations = _list(coverage['limitationsLocalized']);
    final limitations = _list(report['limitations']);
    if (localizedLimitations.isNotEmpty) {
      section('limitations', 'Coverage Limitations', () {
        body.writeln('<ul>');
        for (final item in localizedLimitations) {
          body.writeln('<li>${_e(item)}</li>');
        }
        body.writeln('</ul>');
      });
    } else if (limitations.isNotEmpty) {
      section('limitations', 'Coverage Limitations', () {
        body.writeln('<ul>');
        for (final raw in limitations) {
          final limitation = _map(raw);
          final code = '${limitation['code'] ?? '—'}';
          final text = limitation['text'];
          body.writeln(
            '<li><code>${_e(code)}</code>'
            '${text == null ? '' : ' — ${_e(text)}'}</li>',
          );
        }
        body.writeln('</ul>');
      });
    }

    // 网络线索：CLI 目前不采集（`network` 在 unavailableSections 里，键不存在），
    // 整节不渲染；GUI 形状的报告带 `network` 时按同一标记输出。
    if (report['network'] is Map) {
      section('network', 'Static network clues', () {
        final clues = _list(network['clues']);
        final derivedClues = _list(network['derivedClues']);
        if (clues.isEmpty && derivedClues.isEmpty) {
          body.writeln(
            '<p class="note">No network clues extracted. This does not mean there is no network behavior.</p>',
          );
        } else {
          if (clues.isNotEmpty) {
            body.writeln(
              '<table><thead><tr><th>Type</th>'
              '<th>Value</th>'
              '<th>Source</th></tr></thead><tbody>',
            );
            for (final item in clues) {
              final c = _map(item);
              final type = c['typeLocalized'] ?? c['type'] ?? '';
              body.writeln('<tr><td><span class="tag">${_e(type)}</span></td>');
              body.writeln(
                '<td><code>${_e(c['value'] ?? '')}</code></td><td><code>${_e(c['sourcePath'] ?? '—')}</code></td></tr>',
              );
            }
            body.writeln(
              '</tbody></table><div class="note">${_e('Static string extraction only; this does not mean these endpoints were contacted at runtime.')}</div>',
            );
          }
          if (derivedClues.isNotEmpty) {
            body.writeln(
              '<h3>Decoded candidates (${derivedClues.length})</h3>',
            );
            body.writeln(
              '<div class="note">${_e('Candidates derived by decoding encoded strings (base64 / base64url / hex / reversed). They are static hints only, not proof of runtime access.')}</div>',
            );
            body.writeln(
              '<table><thead><tr><th>Type</th>'
              '<th>Value</th>'
              '<th>Encoding</th>'
              '<th>Source</th></tr></thead><tbody>',
            );
            for (final item in derivedClues) {
              final c = _map(item);
              final type = c['typeLocalized'] ?? c['type'] ?? '';
              final encoding = c['encodingLocalized'] ?? c['encoding'] ?? '';
              body.writeln('<tr><td><span class="tag">${_e(type)}</span></td>');
              body.writeln(
                '<td><code>${_e(c['value'] ?? '')}</code></td><td>${_e(encoding)}</td>',
              );
              body.writeln(
                '<td><code>${_e(c['sourcePath'] ?? '—')}</code></td></tr>',
              );
            }
            body.writeln('</tbody></table>');
          }
        }
      });
    }

    // 结构证据：CLI 对齐报告把 `artifacts` / `loadGraph` 置为 null，整节不渲染。
    if (security['artifacts'] is Map || security['loadGraph'] is Map) {
      section('structure', 'Structural evidence', () {
        body.writeln('<div class="cards">');
        body.writeln(_card(_e(artifacts['totalEntries'] ?? 0), 'ZIP ENTRIES'));
        body.writeln(
          _card(_e(artifacts['inventoriedEntries'] ?? 0), 'SECURITY ARTIFACTS'),
        );
        body.writeln(_card(_e(_list(graph['nodes']).length), 'LOAD NODES'));
        body.writeln(_card(_e(_list(graph['edges']).length), 'LOAD EDGES'));
        body.writeln('</div>');
      });
    }

    _cliExtras(body, section, report, input, app);

    if (toc.isNotEmpty) {
      b.writeln(
        '<nav class="toc">${toc.map((entry) => '<a href="#${entry.$1}">${_e(entry.$2)}</a>').join()}</nav>',
      );
    }
    b.write(body);
    b.writeln(
      '<footer>Generated from real static analysis results. Findings are static clues, not a malware verdict; evidence gaps are marked in coverage and findings.</footer>',
    );
    b.writeln('</main></body></html>');
    return b.toString();
  }

  /// CLI 独有的分节：GUI 报告里没有这些数据，按「有才写」追加在共享小节之后。
  static void _cliExtras(
    StringBuffer body,
    void Function(
      String id,
      String title,
      void Function() write, {
      String? tocLabel,
    })
    section,
    Map<String, dynamic> report,
    Map<String, dynamic> input,
    Map<String, dynamic> app,
  ) {
    // Artifact 附加字段（头部已给文件名 / 大小 / SHA-256 / 平台 / 生成时间 / schema）。
    final artifactRows = <(String, String)>[
      if (_string(input['path']) case final path?) ('Path', path),
      if (_string(input['archiveType']) case final archive?)
        ('Archive type', archive),
      if (_string(app['minSdk']) case final minSdk?) ('minSdk', minSdk),
      if (_string(app['targetSdk']) case final targetSdk?)
        ('targetSdk', targetSdk),
      if (_string(app['compileSdk']) case final compileSdk?)
        ('compileSdk', compileSdk),
      if (app['debuggable'] != null)
        ('Debuggable', app['debuggable'] == true ? 'yes' : 'no'),
    ];
    if (artifactRows.isNotEmpty) {
      section('artifact', 'Artifact', () {
        body.writeln('<table><tbody>');
        for (final (label, value) in artifactRows) {
          body.writeln(
            '<tr><th>${_e(label)}</th><td class="mono">${_e(value)}</td></tr>',
          );
        }
        body.writeln('</tbody></table>');
      });
    }

    if (report.containsKey('permissions')) {
      final permissions = _list(report['permissions']);
      section('permissions', 'Permissions (${permissions.length})', () {
        if (permissions.isEmpty) {
          body.writeln('<p class="note">No permissions declared.</p>');
        } else {
          body.writeln('<table><tbody>');
          for (final permission in permissions) {
            body.writeln(
              '<tr><td class="mono">${_e(_string(permission) ?? '—')}</td></tr>',
            );
          }
          body.writeln('</tbody></table>');
        }
      }, tocLabel: 'Permissions');
    }

    // 组件清单（SBOM）：按 native / components / dex 分组。
    final libraries = _map(report['libraries']);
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
      section('components', 'Components ($libraryTotal)', () {
        body.writeln(
          '<table><thead><tr><th>Group</th><th>Component</th>'
          '<th>Hits</th><th>Rule</th></tr></thead><tbody>',
        );
        for (final (group, items) in libraryGroups) {
          for (final raw in items) {
            final item = _map(raw);
            final hits = item['hits'];
            final hitsText = hits is List
                ? '${hits.length}'
                : (_string(item['count']) ?? '—');
            body.writeln(
              '<tr><td>${_e(group)}</td>'
              '<td>${_e(_string(item['label']) ?? '—')}</td>'
              '<td>${_e(hitsText)}</td>'
              '<td class="mono">${_e(_string(item['ruleId']) ?? '—')}</td></tr>',
            );
          }
        }
        body.writeln('</tbody></table>');
      }, tocLabel: 'Components');
    }

    // 离线漏洞匹配：只有传了 --vuln 才会出现。CLI 原始形状是
    // `{database, componentCount, hits: [...]}`（GUI 报告同形状），命中在
    // `hits` 里；兼容直接给条目数组的旧输入。
    final rawVulnerabilities = report['vulnerabilities'];
    final vulnerabilities = rawVulnerabilities is Map
        ? _list(_map(rawVulnerabilities)['hits'])
        : _list(rawVulnerabilities);
    if (vulnerabilities.isNotEmpty) {
      section(
        'vulnerabilities',
        'Vulnerabilities (${vulnerabilities.length})',
        () {
          body.writeln(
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
            body.writeln(
              '<tr><td>${_e(_string(hit['severity']) ?? '—')}</td>'
              '<td class="mono">${_e(_string(hit['id']) ?? '—')}</td>'
              '<td class="mono">${_e(cvss.isEmpty ? '—' : cvss)}</td>'
              '<td class="mono">${_e(_string(hit['coordinate']) ?? '—')}</td>'
              '<td>${_e(_string(hit['summary']) ?? '—')}</td></tr>',
            );
          }
          body.writeln('</tbody></table>');
        },
        tocLabel: 'Vulnerabilities',
      );
    }

    // 敏感信息：CLI 原始形状是 `{scanner, scannedEntries, matches: [...]}`，
    // 对齐报告已规整成条目数组（`buildGuiAlignedReport`）；这里两种都认。
    final rawSecrets = report['secrets'];
    final secrets = rawSecrets is Map
        ? _list(_map(rawSecrets)['matches'])
        : _list(rawSecrets);
    if (secrets.isNotEmpty) {
      section('secrets', 'Secrets', () {
        body.writeln(
          '<table><thead><tr><th>Kind</th>'
          '<th>Confidence</th><th>Redacted value</th><th>Location</th></tr></thead><tbody>',
        );
        for (final raw in secrets) {
          final secret = _map(raw);
          body.writeln(
            '<tr><td>${_e(_string(secret['kind']) ?? '—')}</td>'
            '<td>${_e(_string(secret['confidence']) ?? '—')}</td>'
            '<td class="mono">${_e(_string(secret['redactedValue']) ?? '—')}</td>'
            '<td class="mono">${_e(_string(secret['location']) ?? '—')}</td></tr>',
          );
        }
        body.writeln('</tbody></table>');
      });
    }
  }

  /// 平台列：JSON 里是枚举名（`android` / `ios`），报告里给人读成
  /// `Android` / `iOS`；未知值原样保留，不猜。
  static String _platformLabel(Object? raw) {
    if (raw == null) return '—';
    final key = '$raw';
    return switch (key) {
      'android' => 'Android',
      'ios' => 'iOS',
      _ => key,
    };
  }

  static String _card(String num, String label) =>
      '<div class="card"><div class="num">$num</div><div class="label">$label</div></div>';

  /// 严重度徽标：`P0`…`P3` / `INFO` / `?`（与 GUI 的 `SecurityLabelText` 同口径）。
  /// 认不出的原样大写返回，不吞掉未知档位。
  static String _severityLabel(String raw) => switch (raw) {
    'p0' => 'P0',
    'p1' => 'P1',
    'p2' => 'P2',
    'p3' => 'P3',
    'info' => 'INFO',
    'unknown' => '?',
    final other => other.toUpperCase(),
  };

  /// 严重度在表格里的颜色分组，与 CSS 的 `.high` / `.review` / `.info` 对齐。
  static String _severityClass(String severity) => switch (severity) {
    'p0' || 'p1' || 'high' => 'high',
    'p2' || 'p3' || 'review' => 'review',
    _ => 'info',
  };

  /// 置信度文案：与 GUI 英文语言包同一套词（Confirmed / Suspected /
  /// Capability only / Unknown），不把枚举名 `independentCapability` 印给读者。
  static String _confidenceLabel(String raw) => switch (raw) {
    'confirmed' => 'Confirmed',
    'suspected' => 'Suspected',
    'independentCapability' => 'Capability only',
    'unknown' => 'Unknown',
    final other => other,
  };

  /// 覆盖状态文案：与 GUI 英文语言包同一套词。
  static String _coverageStatusLabel(String raw) => switch (raw) {
    'covered' => 'Covered',
    'partial' => 'Partially covered',
    'notCovered' => 'Not covered',
    'notApplicable' => 'Not applicable',
    'notScanned' => 'Not scanned',
    'failed' => 'Failed',
    final other => other,
  };

  /// 证据来源文案：CLI 的 `source` 是枚举名，这里按 GUI 英文语言包映射成
  /// 可读标签；认不出的原样返回。
  static String _evidenceSourceLabel(String raw) => switch (raw) {
    'manifest' => 'AndroidManifest.xml',
    'networkSecurityConfig' => 'network security config',
    'infoPlist' => 'Info.plist',
    'privacyInfo' => 'PrivacyInfo.xcprivacy',
    'dexString' => 'DEX strings',
    'dexMethodReference' => 'DEX method references',
    'machoSymbol' => 'Mach-O symbols',
    'nativeSymbol' => 'native library symbols',
    'nativeString' => 'native library strings',
    'zipEntry' => 'archive entry',
    'provisioning' => 'provisioning / entitlements',
    'runtime' => 'runtime observation',
    'artifactEntry' => 'artifact inventory',
    'loadGraph' => 'load graph',
    'sealDigest' => 'seal digest',
    'iocDatabase' => 'threat intel (deferred)',
    'officialBaseline' => 'official baseline',
    'other' => 'other',
    final other => other,
  };

  /// 覆盖量：优先用渲染副本里的 `ratioText`（与 GUI / Markdown 同口径），
  /// 否则用 covered / limit；无法量化时显示 `—` —— 不写「0 / —」。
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

  /// 发现项证据：最多 6 条，其余合并成「N more」（与 GUI 一致）。
  static String _evidenceList(Object? raw) {
    final list = _list(raw);
    if (list.isEmpty) {
      return '<span class="note">No itemized evidence</span>';
    }
    final b = StringBuffer();
    for (final item in list.take(6)) {
      final e = _map(item);
      final source =
          e['sourceLocalized'] ?? _evidenceSourceLabel('${e['source'] ?? ''}');
      b.write('<div><code>${_e(source)}</code> ');
      b.write('<code>${_e(e['location'] ?? '')}</code>');
      final detail = e['detail'];
      if (detail != null && '$detail'.isNotEmpty) {
        b.write('<br><span class="note">${_e(detail)}</span>');
      }
      b.write('</div>');
    }
    if (list.length > 6) {
      b.write('<div class="note">${list.length - 6} more</div>');
    }
    return b.toString();
  }

  static Map<String, dynamic> _severityCounts(
    Map<String, dynamic> summary,
    Map<String, dynamic> security,
    List<dynamic> findings,
  ) {
    final fromSummary = _map(summary['counts']);
    if (fromSummary.isNotEmpty) return fromSummary;
    final fromSecurity = _map(security['severityCounts']);
    if (fromSecurity.isNotEmpty) return fromSecurity;
    final counted = <String, int>{};
    for (final raw in findings) {
      final severity = _string(_map(raw)['severity']) ?? 'unknown';
      counted[severity] = (counted[severity] ?? 0) + 1;
    }
    return counted;
  }

  static int _countOf(Map<String, dynamic> counts, List<String> keys) {
    var sum = 0;
    for (final key in keys) {
      final value = counts[key];
      if (value is num) sum += value.toInt();
    }
    return sum;
  }

  static int _gapCount(Map<String, dynamic> coverage) {
    const gapStatuses = {'partial', 'notCovered', 'notScanned', 'failed'};
    var count = 0;
    for (final raw in _list(coverage['entries'])) {
      final status = _string(_map(raw)['status']);
      if (status != null && gapStatuses.contains(status)) count++;
    }
    return count;
  }

  /// 人类可读的字节数（与 GUI 同一套格式）。报告里不写科学计数法。
  static String _fmtBytes(Object? raw) {
    final n = raw is num ? raw.toInt() : int.tryParse('$raw') ?? 0;
    if (n <= 0) return '—';
    if (n >= 1024 * 1024) return '${(n / 1024 / 1024).toStringAsFixed(1)} MB';
    if (n >= 1024) return '${(n / 1024).toStringAsFixed(1)} KB';
    return '$n B';
  }

  static Map<String, dynamic> _map(Object? value) =>
      value is Map ? value.cast<String, dynamic>() : const {};

  static List<dynamic> _list(Object? value) => value is List ? value : const [];

  static String? _string(Object? value) => value == null ? null : '$value';

  static String _e(Object? raw) => const HtmlEscape().convert('${raw ?? ''}');

  /// 与 GUI HTML 报告（`lib/utils/html_report.dart`）完全相同的样式表，
  /// 两个入口导出的页面外观与交互一致。
  static const _css = '''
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
}
