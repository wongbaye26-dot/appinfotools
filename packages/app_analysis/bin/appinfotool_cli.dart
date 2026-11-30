import 'dart:convert';
import 'dart:io';

import 'package:app_analysis/app_analysis.dart';
import 'package:app_analysis/src/sbom_cli.dart';
import 'package:path/path.dart' as p;

const _usage = '''
AppInfoTool CLI — 无头分析 APK/XAPK

用法:
  appinfotool_cli <安装包路径> [选项]

选项:
  --rules <路径>    LibChecker 规则 JSON（默认自动探测 assets/libchecker/libchecker_v5.json）
  --out <路径>      写入文件；缺省输出到 stdout
  --format <json|report|sarif|markdown|html|cyclonedx|spdx>
                    输出格式（默认 json）：report 为与 GUI 报告同一 schema
                    （v16，CLI 未产出的分节在 unavailableSections 列出）；
                    sarif 为 SARIF 2.1.0（可喂给 GitHub Code Scanning）；
                    markdown / html 为英文人读报告
  --compact         JSON 不缩进（仅 json 格式）
  --secrets         额外扫描文本条目里的敏感信息（默认不扫）
  --call-graph      额外输出类级调用关系与敏感 API 命中（默认不扫）
  --vuln <file>     用本地 OSV 库（JSON/NDJSON）匹配 Maven/npm/PyPI 坐标
  --quiet           不打印 stderr 摘要
  -h, --help        显示帮助

退出码: 0 成功；1 参数或分析失败；2 用法错误。
''';

Future<int> main(List<String> args) async {
  String? path;
  String? rules;
  String? out;
  var format = 'json';
  var scanSecrets = false;
  var callGraph = false;
  String? vulnerabilityDb;
  var compact = false;
  var quiet = false;

  for (var index = 0; index < args.length; index++) {
    final arg = args[index];
    switch (arg) {
      case '-h':
      case '--help':
        stdout.write(_usage);
        return 0;
      case '--secrets':
        scanSecrets = true;
      case '--call-graph':
        callGraph = true;
      case '--vuln':
        if (index + 1 >= args.length) {
          stderr.writeln('--vuln 需要一个文件路径（本地 OSV 库）');
          return 2;
        }
        vulnerabilityDb = args[++index];
      case '--compact':
        compact = true;
      case '--quiet':
        quiet = true;
      case '--rules':
        if (index + 1 >= args.length) {
          stderr.writeln('--rules 需要一个路径');
          return 2;
        }
        rules = args[++index];
      case '--format':
        if (index + 1 >= args.length) {
          stderr.writeln('--format 需要 json 或 sarif');
          return 2;
        }
        format = args[++index];
        if (format != 'json' &&
            format != 'report' &&
            format != 'sarif' &&
            format != 'markdown' &&
            format != 'html' &&
            format != 'cyclonedx' &&
            format != 'spdx') {
          stderr.writeln(
            '未知输出格式：$format（支持 json / report / sarif / markdown / '
            'html / cyclonedx / spdx）',
          );
          return 2;
        }
      case '--out':
        if (index + 1 >= args.length) {
          stderr.writeln('--out 需要一个路径');
          return 2;
        }
        out = args[++index];
      default:
        if (arg.startsWith('-')) {
          stderr.writeln('未知选项：$arg');
          return 2;
        }
        if (path != null) {
          stderr.writeln('只接受一个安装包路径');
          return 2;
        }
        path = arg;
    }
  }

  if (path == null) {
    stderr.write(_usage);
    return 2;
  }

  try {
    final started = DateTime.now();
    final outcome = await HeadlessAnalyzer.analyze(
      path,
      rulesPath: rules,
      scanSecrets: scanSecrets,
      callGraph: callGraph,
      vulnerabilityDbPath: vulnerabilityDb,
    );
    if (outcome == null) {
      stderr.writeln('分析失败：没有产出结果');
      return 1;
    }
    final text = switch (format) {
      'report' => jsonEncode(buildGuiAlignedReport(outcome.json)),
      'cyclonedx' => CliSbom.cyclonedx(outcome.json),
      'spdx' => CliSbom.spdx(outcome.json),
      'sarif' => SarifBuilder.fromReport(outcome.json),
      'markdown' => ReportMarkdown.render(outcome.json),
      'html' => ReportHtml.fromCliJson(outcome.json),
      _ =>
        compact
            ? jsonEncode(outcome.json)
            : const JsonEncoder.withIndent('  ').convert(outcome.json),
    };
    if (out != null) {
      final file = File(out);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync('$text\n');
    } else {
      stdout.writeln(text);
    }
    if (!quiet) {
      final security = outcome.json['security'] as Map<String, dynamic>?;
      final findings = security?['findingCount'] ?? 0;
      final elapsed = DateTime.now().difference(started).inMilliseconds;
      stderr.writeln(
        '已分析 ${p.basename(path)}：$findings 项发现，$elapsed ms'
        '${out != null ? ' → $out' : ''}',
      );
    }
    return 0;
  } on SignalException catch (error) {
    stderr.writeln(error.message);
    return 1;
  } catch (error) {
    stderr.writeln('分析异常：$error');
    return 1;
  }
}
