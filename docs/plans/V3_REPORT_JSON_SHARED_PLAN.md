# 报告 JSON 共享实现：盘点与迁移方案

## 现状

| 位置 | 职责 | 依赖 |
| --- | --- | --- |
| `lib/utils/analysis_report.dart:2998` `renderJson` | GUI 报告 JSON（3,500 行文件的一部分） | `PackageAnalysisResult`、`AnalysisRun`、`ReportExtras`、`Translations` |
| `packages/app_analysis/lib/src/report_v14.dart` `buildGuiAlignedReport` | CLI `--format report` 的搬运映射 | 只有 CLI 自己的 Map |
| `packages/analysis_model/lib/src/report_schema.dart`（本轮新增） | schema 版本 + 顶层键清单 | 无 |

JSON 组装的辅助函数（都在 `analysis_report.dart` 里）：`_fieldStatus:2969`、`_evidenceJson:3371`、
`_cryptoTheftJson:3380`、`_baselineJson:3417`、`_artifactInventoryJson:3427`、`_loadGraphJson:3451`、
`_sealJson:3475`、`_libraryGroupJson:487`、`_librariesJson:504`。

## 为什么不能直接搬

`renderJson` 的入参是 app 层的 `PackageAnalysisResult`，它聚合了 APK/IPA/AAB 三套解析结果；
`AnalysisRun`、`ReportExtras` 也在 app 层。把这些类型搬进 `analysis_model` 等于把 app 的领域模型
下移，牵动历史、对比、UI 状态。`Translations` 更难：`limitations` 里有人读句子。

## 分阶段

0. **契约收紧（已完成）**：`required` 增至 6 个键，两端测试断言「键在、且除 `security` 外非 null」。
1. **P0 共享常量（已完成）**：`ReportSchema.version` / `topLevelKeys` / `cliUnavailableSections`
   / `cliExtraKeys` 单点定义，GUI 与 CLI 都引用；测试断言 CLI 产出键 ⊆ 契约键 ∪ 额外键，
   且「产出」与「声明缺失」不相交。
2. **P1 抽纯函数（已完成）**：`packages/analysis_model/lib/src/report_sections.dart` 里
   `evidenceJson` / `cryptoTheftJson` / `baselineJson` / `artifactInventoryJson` /
   `loadGraphJson` / `sealJson` 六个函数，GUI 改为调用，`analysis_report.dart` 删掉对应私有实现
   （少了约 130 行重复）；`packages/analysis_model/test/report_sections_test.dart` 锁定键名。
3. **P2 统一 findings 与 coverage（已完成）**：`findingsJson` / `coverageJson` 进
   `report_sections.dart`。`coverage.limitations` 用的是 `AnalysisLimitation.fallback`
   （引擎给的英文回退），不是 UI 译文 —— 共享层因此仍与 Flutter 无关。
4. **P3 黄金样本对照**：`test/fixtures/report/golden_*.json` 由 GUI 生成、CLI 复跑，
   逐键 diff（允许 CLI 缺席的 `unavailableSections`），把「两套代码」的不一致变成红灯。
5. **P4（可选）** CLI 直接构造 `analysis_model` 的结构化输入，不再经 `cli.v1` 中转。

## 风险与约束

- 契约文件已收紧 `required`（`reportSchemaVersion`/`findings`/`security`/`inputArtifact`/`application`/`coverage`），
  并由 `test/report_contract_required_test.dart`（GUI）与 `report_alignment_test`（CLI）两端守门。
  顶层 `additionalProperties` 已收紧为 **false**，并补齐了全部 27 个顶层键的类型；
  CLI 的三个额外键与 `unavailableSections` 也已进契约。实例校验由
  `packages/analysis_model/lib/schema_validation.dart`（最小子集校验器）完成，
  两端各有一条真实数据的校验测试。
- 不建议为了共享而给 CLI 引入 Flutter 依赖；`analysis_model` 必须保持纯 Dart。
- 任何一步都要保留 `unavailableSections` 语义：CLI 没做的部分不能变成空数组。

## 本轮落地

- `ReportSchema`（版本/键清单/CLI 缺失与额外键）
- `report_alignment_test` 的集合自洽断言；`report_schema_v14_test` 增加契约键覆盖断言
- CLI `unavailableSections` 输出改为排序列表（`Set` 不是 JSON 可编码类型）
