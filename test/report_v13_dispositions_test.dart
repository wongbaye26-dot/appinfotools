import 'dart:convert';

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/models/analysis/package_analysis_result.dart';
import 'package:apk_info_tool/utils/analysis_report.dart';
import 'package:apk_info_tool/utils/report_extras.dart';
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

  test('schema v15：JSON 写入处置映射，Markdown 带说明与计数', () {
    final extras = ReportExtras(
      dispositions: const {'v1:abc': 'false_positive', 'v1:def': 'accepted'},
    );
    final json = AnalysisReport.renderJson(
      result(),
      t: t,
      generatedAt: DateTime.utc(2026, 11, 28),
      extras: extras,
    );
    final map = jsonDecode(json) as Map<String, dynamic>;
    expect(map['reportSchemaVersion'], 15);
    expect(map['dispositions'], {
      'v1:abc': 'false_positive',
      'v1:def': 'accepted',
    });

    final markdown = AnalysisReport.render(
      result(),
      t,
      generatedAt: DateTime.utc(2026, 11, 28),
      extras: extras,
    );
    expect(markdown, contains('## ${t.report.dispositions}'));
    expect(markdown, contains(t.report.disposition_hint));
    expect(markdown, contains('| false_positive | 1 |'));
    expect(markdown, contains('| accepted | 1 |'));
  });

  test('没有处置时整键不出现，也不产生空章节', () {
    final json = AnalysisReport.renderJson(
      result(),
      t: t,
      generatedAt: DateTime.utc(2026, 11, 28),
      extras: ReportExtras(dispositions: const {}),
    );
    expect(json, isNot(contains('dispositions')));
    final markdown = AnalysisReport.render(
      result(),
      t,
      generatedAt: DateTime.utc(2026, 11, 28),
      extras: ReportExtras(dispositions: const {}),
    );
    expect(markdown, isNot(contains('## ${t.report.dispositions}')));
  });
}
