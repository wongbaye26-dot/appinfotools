# AI 证据包本地准备阶段基线（2026-12-18）

> **日期**：2026-12-18（Asia/Bangkok）
> **环境**：macOS arm64（Apple M4），Flutter 3.50.2 stable
> **工具**：`tool/perf_probe_ai_evidence_test.dart`（**不在** CI 门禁）
> **性质**：单次测量的本地基线，不是统计基准；不同机器 / 样本会波动
> **范围**：只测**不依赖真实模型 Key** 的本地部分 —— 无头分析、证据包构建、
> 批量拆分与 prompt 序列化。**不含**真实模型请求耗时、真实 token 计费与费用。
> `estimatedTokens` 是 `字符数 / 4` 的粗估，不是分词器计数。

---

## 0. 为什么有这份基线

审计 P2-11 指出「3.1.0 无 AI 性能基准」。真实模型端到端仍缺 Key（P1-6），
但本地取证阶段可以先量起来：它决定了每次研判要发多少条证据、拆几批、prompt
多大。本基线同时记录一次在跑探针时发现的真实缺陷（见 §2）。

## 1. 运行方式

```bash
# 默认夹具（仓库内小夹具）
NO_PROXY=127.0.0.1,localhost,::1 \
  ~/development/flutter/bin/flutter test tool/perf_probe_ai_evidence_test.dart

# 指定真实样本（只读，不入库）
BENCH_FILES=/path/to/app.apk:/path/to/app.ipa \
NO_PROXY=127.0.0.1,localhost,::1 \
  ~/development/flutter/bin/flutter test tool/perf_probe_ai_evidence_test.dart
```

每行输出一个 JSON：`analysisMs`（`HeadlessAnalyzer.analyze`，
`scanSecrets: true, callGraph: true`）、`evidenceBuildMs`（`AiCli.buildEvidence`）、
`promptRenderMs`（逐批 `renderEvidencePrompt`）、`items` / `omittedItems` /
`batches` / `estimatedTokens` / `maxBatchTokens` / `promptChars` /
`sufficiency`。

## 2. 探针发现并修复的缺陷

`AiCli.buildEvidence` 原先只认「与 GUI 对齐的报告 JSON」形状
（`inputArtifact`、顶层 `findings`、`coverage.entries`、`secrets.matches[].path`），
而 `appinfotool --ai` 实际传入的是 `HeadlessAnalyzer.analyze` 的原始输出
（`file.sha256` / `platform`、`security.findings`、`security.coverage` 列表、
`secrets.matches[].location`）。结果是 **CLI `--ai` 在真实 APK 上取证几乎恒为空**：
修复前同一份 EmoMusic APK（27 条安全发现）只产出 1 条证据（32 tokens），
修复后产出 28 条（27 条发现 + 1 条敏感信息汇总）、2 批、3,573 tokens。

修复：`AiCli.buildEvidence` / `coverageOf` / `AiCli.run` 同时接受两种形状
（缺字段跳过、不补默认值），并新增原始输出形状的单元测试。
`packages/app_analysis/lib/app_analysis.dart` 导出 `src/ai_cli.dart`。

## 3. 测量结果（2026-12-18）

| 样本 | 大小 | 安全发现 | 分析 ms | 取证 ms | prompt 渲染 ms | 证据条数 | 批次 | 估算 tokens | 最大批次 tokens | prompt 字符 | sufficiency |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| `EmoMusic-v4.0.0-universal.apk` | 44,320,871 B | 27 | 5,217 | 11.97 | 3.33 | 28 | 2 | 3,573 | 2,985 | 18,002 | `canAnalyze=true`（`coverage_not_scanned`） |
| `sun_signed.ipa`（修复后） | 42,465,437 B | 17 | 8,137 | 7.94 | 4.82 | 17 | 1 | 2,426 | 2,426 | 11,655 | `canAnalyze=true` |
| `wnsr_signed.ipa`（修复后） | 51,883,131 B | 16 | 3,796 | 0.85 | 0.57 | 16 | 1 | 2,255 | 2,255 | 10,896 | `canAnalyze=true` |
| `icon-png.apk`（夹具） | 9,439 B | 0 | 601 | 29.02 | 6.95 | 0 | 1 | 0 | 0 | 357 | `canAnalyze=false`（`no_evidence`） |

- EmoMusic 复测（同机同命令）：`analysisMs` 5,217 ms、`evidenceBuildMs` 11.97 ms、
  `items` 28、`batches` 2、`estimatedTokens` 3,573 —— 与上表一致；分析耗时单次
  波动约 ±1.3 s（首次 6,537 ms）。
- 本地取证与打包相对分析可忽略（约 12 ms / 5,217 ms）；预算裁剪未触发
  （`omittedItems=0`、`budgetExceeded=false`），但单批已接近 `maxBatchTokens=3000`
  的上限（2,985），发现再多的包会被拆成更多批。
- **IPA 现已接入同一套 iOS 安全审计**（同日后续改动）：`IpaAnalysisReader`
  移入 `ipa_parser` 包供 GUI 与 CLI 共用，`HeadlessAnalyzer` 的 IPA 路径不再
  `security: null`。修复后复测：`sun_signed.ipa` 17 条发现 → 17 条证据 / 1 批 /
  2,426 估算 tokens（分析 8,137 ms）；`wnsr_signed.ipa` 16 条发现 → 16 条证据 /
  1 批 / 2,255 tokens（分析 3,796 ms），两者 `canAnalyze=true`。

## 4. 仍缺的（不得由本基线推断）

- 真实模型请求延迟、重试率、真实 token 计数（分词器）与费用（P1-6 / P2-11）。
- Windows / Linux 机器上的数字。
- 大包（>100 MB）与加固包、多批证据的端到端耗时分布。
