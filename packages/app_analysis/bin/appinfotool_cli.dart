import 'dart:convert';
import 'dart:io';

import 'package:app_analysis/app_analysis.dart';
import 'package:app_analysis/src/gate_cli.dart';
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
  --vuln-nvd <file> 可选：NVD JSON 2.0/1.1 富化文件，为命中的公告补充 CVSS
                    分数、引用与发布时间（需同时指定 --vuln）
  --ai              运行 AI 研判（需要 --ai-key 或环境变量 APPINFOTOOL_AI_KEY）
  --ai-format <json|markdown|html>
                    AI 报告格式（默认 json）
  --ai-provider <openai|deepseek|gemini|compatible>  默认 deepseek
  --ai-base-url <url>  AI 端点（缺省用该服务商的默认值）
  --ai-model <name>  模型名（缺省用该服务商的默认值）
  --ai-key <key>     API Key；更推荐放环境变量，避免进 shell 历史
  --ai-out <路径>    AI 报告写入文件；缺省输出到 stdout
  --ai-lang <zh|en>  AI 报告语言（默认 zh；只影响 Markdown 的标题与旁注）
  --fail-on <p0|p1|p2|p3|any>
                    发现项达到该严重度阈值时以退出码 3 结束（CI 门禁）；
                    p0–p3 只统计风险档位，any 统计所有发现项
  --baseline <路径>  只把相对该基线新增或升级的发现算作违规（需配合 --fail-on）
  --quiet           不打印 stderr 摘要
  -h, --help        显示帮助

退出码: 0 成功；1 参数或分析失败；2 用法错误；3 门禁未通过（分析成功但存在
        达到阈值的发现）。
''';

Future<void> main(List<String> args) async {
  // `dart run` 不把 `Future<int> main()` 的返回值当进程退出码（实测恒为 0），
  // 必须显式写 `exitCode`；否则文档里的 1 / 2 / 3 全部失效。
  exitCode = await _run(args);
}

Future<int> _run(List<String> args) async {
  String? path;
  String? rules;
  String? out;
  var format = 'json';
  var scanSecrets = false;
  var callGraph = false;
  String? vulnerabilityDb;
  String? vulnerabilityNvd;
  var compact = false;
  var quiet = false;
  var ai = false;
  var aiFormat = 'json';
  var aiProvider = 'deepseek';
  String? aiBaseUrl;
  String? aiModel;
  String? aiKey;
  String? aiOut;
  var aiLang = 'zh';
  String? failOn;
  String? baselinePath;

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
      case '--vuln-nvd':
        if (index + 1 >= args.length) {
          stderr.writeln('--vuln-nvd 需要一个文件路径（NVD JSON 2.0/1.1）');
          return 2;
        }
        vulnerabilityNvd = args[++index];
      case '--ai':
        ai = true;
      case '--ai-format':
        if (index + 1 >= args.length) {
          stderr.writeln('--ai-format 需要 json、markdown 或 html');
          return 2;
        }
        aiFormat = args[++index];
        if (aiFormat != 'json' &&
            aiFormat != 'markdown' &&
            aiFormat != 'html') {
          stderr.writeln('未知 AI 输出格式：$aiFormat（支持 json / markdown / html）');
          return 2;
        }
      case '--ai-provider':
        if (index + 1 >= args.length) {
          stderr.writeln('--ai-provider 需要服务商名');
          return 2;
        }
        aiProvider = args[++index];
        if (aiProvider != 'openai' &&
            aiProvider != 'deepseek' &&
            aiProvider != 'gemini' &&
            aiProvider != 'compatible') {
          stderr.writeln('未知服务商：$aiProvider');
          return 2;
        }
      case '--ai-base-url':
        if (index + 1 >= args.length) {
          stderr.writeln('--ai-base-url 需要一个 URL');
          return 2;
        }
        aiBaseUrl = args[++index];
      case '--ai-model':
        if (index + 1 >= args.length) {
          stderr.writeln('--ai-model 需要模型名');
          return 2;
        }
        aiModel = args[++index];
      case '--ai-key':
        if (index + 1 >= args.length) {
          stderr.writeln('--ai-key 需要 Key');
          return 2;
        }
        aiKey = args[++index];
      case '--ai-lang':
        if (index + 1 >= args.length) {
          stderr.writeln('--ai-lang 需要 zh 或 en');
          return 2;
        }
        aiLang = args[++index];
        if (aiLang != 'zh' && aiLang != 'en') {
          stderr.writeln('未知 AI 报告语言：$aiLang（支持 zh / en）');
          return 2;
        }
      case '--ai-out':
        if (index + 1 >= args.length) {
          stderr.writeln('--ai-out 需要一个路径');
          return 2;
        }
        aiOut = args[++index];
      case '--fail-on':
        if (index + 1 >= args.length) {
          stderr.writeln('--fail-on 需要 p0 / p1 / p2 / p3 / any');
          return 2;
        }
        failOn = args[++index];
        if (!CliGate.isSupportedThreshold(failOn)) {
          stderr.writeln('未知门禁阈值：$failOn（支持 p0 / p1 / p2 / p3 / any）');
          return 2;
        }
      case '--baseline':
        if (index + 1 >= args.length) {
          stderr.writeln('--baseline 需要一个路径');
          return 2;
        }
        baselinePath = args[++index];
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
  if (baselinePath != null && failOn == null) {
    stderr.writeln('--baseline 需要同时指定 --fail-on');
    return 2;
  }
  if (vulnerabilityNvd != null && vulnerabilityDb == null) {
    stderr.writeln('--vuln-nvd 需要同时指定 --vuln（NVD 记录不参与坐标匹配）');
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
      vulnerabilityNvdPath: vulnerabilityNvd,
    );
    if (outcome == null) {
      stderr.writeln('分析失败：没有产出结果');
      return 1;
    }

    Map<String, dynamic>? baselineJson;
    if (baselinePath != null) {
      final file = File(baselinePath);
      if (!file.existsSync()) {
        stderr.writeln('基线文件不存在：$baselinePath');
        return 2;
      }
      try {
        final decoded = jsonDecode(file.readAsStringSync());
        if (decoded is! Map) {
          throw const FormatException('基线不是 JSON 对象');
        }
        baselineJson = decoded.cast<String, dynamic>();
        // 提前校验：基线读不懂不能静默当成「没有基线」。
        CliGate.baselineRanks(
          baselineJson,
          platform: (outcome.json['platform'] ?? 'android').toString(),
        );
      } on FormatException catch (error) {
        stderr.writeln('基线文件无效：${error.message}');
        return 2;
      }
    }
    final gate = failOn == null
        ? null
        : CliGate.evaluate(
            outcome.json,
            failOn: failOn,
            baselineJson: baselineJson,
          );
    if (ai) {
      const defaults = {
        'openai': ('https://api.openai.com/v1', 'gpt-4o-mini'),
        'deepseek': ('https://api.deepseek.com/v1', 'deepseek-chat'),
        'gemini': (
          'https://generativelanguage.googleapis.com',
          'gemini-2.0-flash',
        ),
        'compatible': ('https://example.com/v1', 'model-name'),
      };
      final (defaultUrl, defaultModel) = defaults[aiProvider]!;
      final provider = AiCli.provider(
        providerId: aiProvider,
        baseUrl: aiBaseUrl ?? defaultUrl,
        model: aiModel ?? defaultModel,
        apiKey: aiKey,
      );
      if (provider == null) {
        stderr.writeln('未提供 AI Key：传 --ai-key，或设置环境变量 APPINFOTOOL_AI_KEY');
        return 2;
      }
      final aiText = await AiCli.run(
        outcome,
        provider: provider,
        format: aiFormat,
        language: aiLang == 'zh' ? 'zh-Hans' : 'en',
      );
      await AiCli.write(aiText, outPath: aiOut);
      if (!quiet) {
        stderr.writeln('AI 研判完成（$aiProvider / ${provider.model}）');
      }
      if (gate != null && gate.failed) {
        _reportGateFailure(gate);
        return CliGate.exitCode;
      }
      return 0;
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
    if (gate != null && gate.failed) {
      _reportGateFailure(gate);
      return CliGate.exitCode;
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

void _reportGateFailure(CliGateResult gate) {
  stderr.writeln(gate.message ?? '门禁失败');
  for (final violation in gate.violations.take(10)) {
    stderr.writeln(
      '  - ${violation.ruleId} [${violation.severity}] '
      '${violation.kind} ${violation.fingerprint}',
    );
  }
  if (gate.violations.length > 10) {
    stderr.writeln('  ... 还有 ${gate.violations.length - 10} 条');
  }
}
