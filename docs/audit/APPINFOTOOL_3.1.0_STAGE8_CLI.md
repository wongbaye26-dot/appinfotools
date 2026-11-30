# Stage 8 — CLI、导出与回归

日期：2026-11-30 · 分支 `feature/3.1.0-ai-security`

## 结论

**PASS（A18 部分通过）。** CLI 能独立跑 AI 研判，界面能导出结果；主报告（报告 schema v16）尚未包含 AI 段落，作为已知限制记录。

## 交付

| 文件 | 作用 |
|---|---|
| `packages/ai_analysis/lib/src/report_text.dart` | `AiReportText.json/markdown`：稳定标识 + 原始摘要，不经翻译 |
| `packages/app_analysis/lib/src/ai_cli.dart` | `--ai`：从 CLI JSON 建证据包 → 编排 → 渲染 |
| `packages/app_analysis/bin/appinfotool_cli.dart` | 6 个 `--ai*` 选项；Key 只从参数或 `APPINFOTOOL_AI_KEY` 读 |
| `lib/widgets/ai_analysis_dialog.dart` | 「复制 JSON」「导出 Markdown」 |
| README / README_en | CLI 表格补 `--ai` 及示例 |

## 关键决定

1. **CLI 直接从 `appinfotool.cli.v1` JSON 建证据**，不复用 GUI 的 `PackageAnalysisResult`。无头模式没有那条对象链；为了「看起来统一」去伪造有损转换，证据 id 与覆盖状态反而会对不上。字段映射逐条写在 `ai_cli.dart`，缺字段就跳过。
2. **导出文本不本地化**。存到文件里的东西要能被别人在别的语言环境复现；翻译会随语言版本变。家族 id、严重度、证据 id、模型原文一律保留英文稳定值。
3. **拒绝也算结果**：退出码 0，正文写明 `code` 与原因。脚本不应把「证据不足」当网络错误重试。
4. **AI 段落暂不进主报告**。主报告是「一个包的事实」，AI 结论带模型与时间，混进去会让同一份报告在不同时刻内容不同；要进需要先设计「AI 结论版本」字段，不在本阶段硬塞。

## 测试

- `packages/app_analysis/test/ai_cli_test.dart` 3 条：证据 id 与来源分类、密钥只出脱敏值与哈希、覆盖 `failed` 不被写成 `covered`、空证据拒绝。
- `packages/ai_analysis/test/report_text_test.dart` 3 条：JSON 含执行信息、Markdown 保留原文与证据 id、拒绝态不写「无风险」。
- 全量：见根 `flutter test` 与各包 `dart test` 结果。

## 已知限制

- 主报告 schema v16 不含 AI 段落（见决定 4）。
- CLI `--ai` 没有「只做证据包、不调模型」的干跑开关；调试需要真实 Key。
- 没有并发/多包批处理入口。
