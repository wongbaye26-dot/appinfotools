// schema v16：报告写入离线漏洞匹配结果（未执行时整键不出现）。

import 'dart:convert';

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/models/analysis/package_analysis_result.dart';
import 'package:apk_info_tool/utils/analysis_report.dart';
import 'package:apk_info_tool/utils/report_extras.dart';
import 'package:apk_info_tool/utils/vulnerability_scanner.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t = AppLocale.en.buildSync();

  PackageAnalysisResult result() => PackageAnalysisResult(
        fileName: const FieldValue<String>.extracted(
          'demo.apk',
          source: FieldSource.fileSystem,
        ),
        fileSize: const FieldValue<int>.extracted(
          1024,
          source: FieldSource.fileSystem,
        ),
        platform: PackagePlatform.android,
        android: null,
        ios: null,
        diagnostics: const [],
      );

  VulnerabilityScanReport report({bool hit = true}) => VulnerabilityScanReport(
        databaseLoaded: true,
        vulnerabilityCount: 10,
        componentCount: 3,
        hits: hit
            ? [
                VulnerabilityHit(
                  match: OfflineVulnerabilityMatch(
                    vulnerability: const OfflineVulnerability(
                      id: 'GHSA-test-1',
                      summary: 'lodash issue',
                      severity: 'high',
                      cvssVector: 'CVSS:3.1/AV:N/AC:L',
                      cvssType: 'CVSS_V3',
                      cvssScore: 9.8,
                      published: '2026-01-02T00:00:00Z',
                      references: [
                        OfflineVulnerabilityReference(
                          url: 'https://example.test/advisory',
                          type: 'ADVISORY',
                        ),
                      ],
                      affected: [],
                    ),
                    purl: 'pkg:npm/lodash',
                    version: '4.17.20',
                  ),
                  groupId: '',
                  artifactId: '',
                  ecosystem: 'npm',
                  component: 'lodash@4.17.20',
                ),
              ]
            : const [],
      );

  test('有命中时写入 vulnerabilities 与 Markdown 小节', () {
    final json = AnalysisReport.renderJson(
      result(),
      t: t,
      extras: ReportExtras(vulnerabilities: report()),
      generatedAt: DateTime.utc(2026, 11, 29),
    );
    final map = jsonDecode(json) as Map<String, dynamic>;
    expect(map['reportSchemaVersion'], 16);
    final vuln = map['vulnerabilities'] as Map<String, dynamic>;
    expect((vuln['database'] as Map)['entries'], 10);
    expect((vuln['database'] as Map)['enrichmentEntries'], 0);
    expect(vuln['componentCount'], 3);
    final hits = vuln['hits'] as List;
    final hit = hits.single as Map;
    expect(hit['id'], 'GHSA-test-1');
    expect(hit['coordinate'], 'lodash@4.17.20');
    expect(hit['cvssScore'], 9.8);
    expect(hit['published'], '2026-01-02T00:00:00Z');
    expect(
      (hit['references'] as List).single,
      {
        'url': 'https://example.test/advisory',
        'type': 'ADVISORY',
      },
    );

    final markdown = AnalysisReport.render(
      result(),
      t,
      extras: ReportExtras(vulnerabilities: report()),
      generatedAt: DateTime.utc(2026, 11, 29),
    );
    expect(markdown, contains('## Offline vulnerability match'));
    expect(markdown, contains('GHSA-test-1'));
    expect(markdown, contains('lodash@4.17.20'));
    expect(markdown, contains('9.8 · CVSS:3.1/AV:N/AC:L'));
  });

  test('未采集时整键不出现（不是空数组）', () {
    final json = AnalysisReport.renderJson(
      result(),
      t: t,
      generatedAt: DateTime.utc(2026, 11, 29),
    );
    expect((jsonDecode(json) as Map).containsKey('vulnerabilities'), isFalse);
  });

  test('查了但没有命中时写明「不是结论」', () {
    final markdown = AnalysisReport.render(
      result(),
      t,
      extras: ReportExtras(vulnerabilities: report(hit: false)),
      generatedAt: DateTime.utc(2026, 11, 29),
    );
    expect(markdown,
        contains('No known vulnerabilities in the imported database'));
    expect(markdown, contains('This is not a verdict'));
  });
}
