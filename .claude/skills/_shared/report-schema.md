# 报告 Schema 速查（v16）

事实来源：`packages/analysis_model/lib/src/report_schema.dart`
契约文件：`docs/contracts/analysis-report-v16.schema.json`
生成器：`tool/golden/report_golden_test.dart` → `test/fixtures/report/golden_gui.json`

## 1. 顶层键（24 个，`additionalProperties: false`）

`reportSchemaVersion`、`reportId`、`generatedAt`、`analysisRun`、`inputArtifact`、
`fieldStatus`、`platformFacts`、`application`、`signatureSummary`、`securitySummary`、
`security`、`network`、`splitConsistency`、`findings`、`coverage`、`diagnostics`、
`engineVersions`、`rulesVersions`、`limitations`、`libraries`、`secrets`、
`dispositions`、`sbom`、`vulnerabilities`。

CLI 额外键（只出现在 CLI 输出）：`permissions`、`components`、`producedBy`。

## 2. 分析 Skill 最常读的节点

| 节点 | 结构要点 |
|---|---|
| `findings[]` | `ruleId`、`category`、`severity`、`confidence`、`evidence[]`、`fingerprint` |
| `security.evidence[]` | 证据池；`finding` 里的引用必须在这里能解析 |
| `security.artifacts` | `{entries, entriesComplete, inventoriedEntries, skippedCodes}`（对象，不是数组） |
| `security.loadGraph` | `{nodes, edges, truncated, limit}` |
| `network` | `{domains, ips, clues[]}`，恒为对象；没有线索时是空数组 |
| `coverage` | `{hasGaps, entries[{id,status,covered,limit,noteCode,noteArgs,note}], limitations}` |
| `limitations[]` | v16 起是 `[{code, text}]`；只读 `code` 做判断、`text` 给人看 |
| `secrets[]` | 脱敏值 + `valueSha256` + `location`，无明文 |
| `vulnerabilities` | `{database:{source,loaded,entries}, componentCount, hits[]}`；未启用时不出现 |

## 3. 使用约束

- `security` 可以为 `null`（未做安全分析）——不等于「没有风险」。
- `libraries` 在没识别到 SDK 时**整块不出现**，不是空对象。
- `coverage.entries[].status` 且 `hasGaps` 为真时，必须把缺口写进结论。
- 报告版本不是 16 时，先对照 `docs/contracts/` 相应旧契约，不得按新结构硬读。
