# 架构审计地图

## 分层

| 层 | 路径 | 职责 |
| --- | --- | --- |
| 格式解析 | `packages/apk_parser`、`packages/ipa_parser`、`packages/archive_safety` | 二进制/容器解析，不判风险 |
| 模型 | `packages/analysis_model` | Finding/Evidence/Artifact/LoadGraph/Coverage/Secret/SBOM/ReportSchema |
| 应用编排 | `lib/apkparser`、`lib/ipaparser`、`lib/utils` | 组合解析结果、生成分析结果与报告 |
| 呈现 | `lib/pages`、`lib/widgets`、`lib/ui` | GUI |
| CLI | `packages/app_analysis` | 无 Flutter 依赖的命令行 |
| Skills | `.agents/skills`（源）/ `.claude/skills`（镜像） | Agent 工作流 |

## 常见误判点

- `ApkInfo.securityResult` 与 `FileState.securityResult` 是两份，UI 必须读 `FileState.effectiveSecurityResult`。
- 报告有 GUI 与 CLI 两个 builder：`lib/utils/analysis_report.dart`、`packages/app_analysis/lib/src/report_v14.dart`；契约在 `packages/analysis_model/lib/src/report_schema.dart`。
- CLI 不做验签，`signatureVerdict` 只能是 `inconclusive`。
- `AnalysisRun.snapshot` 只写不读：历史页「打开」是重新解析，不是读快照。

## 判定「已具备」的最低证据

1. 有实现文件且被调用（不是死代码）。
2. 有测试覆盖主路径（不是只有解析器单测）。
3. 在 GUI 或 CLI 至少一个入口可达。
