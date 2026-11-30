# CLI 结果与 GUI 报告的对齐（2.11.x v3 开发期）

`appinfotool_cli --format report` 输出 **与 GUI 报告同一 schema**（`reportSchemaVersion: 16`）的 JSON。
两者结构一致，但**来源不同**：GUI 的报告渲染器在 app 包里、依赖 Flutter 翻译栈，CLI 不能引用；
因此 CLI 侧只做字段搬运与改名（`packages/app_analysis/lib/src/report_v14.dart`），判定逻辑仍在
`HeadlessAnalyzer` 与 `analysis_model` 里。

## 字段对应

| GUI 报告键 | CLI `cli.v1` 来源 | 说明 |
| --- | --- | --- |
| `inputArtifact.fileName/sizeBytes/sha256` | `file.*` | 同一份文件事实 |
| `inputArtifact.platform/archiveType` | `platform` / `archiveType` | 平台与容器类型 |
| `application.packageId` | `package.name` | |
| `application.appName` | `package.label` **或** `package.displayName` | APK 路径用 `label`，AAB 用 `displayName` |
| `application.version/buildNumber/minSdk/targetSdk` | `package.*` | |
| `application.compileSdk/debuggable` | `package.*`（仅 AAB） | APK 不产出，键不存在 |
| `permissions` / `components` | 同名 | |
| `findings` | `security.findings` | 字段名一致 |
| `coverage.hasGaps` | `security.coverage[].status` | 与 `AnalysisCoverage.hasActualGaps` 同判据：`partial/notCovered/notScanned/failed` 为缺口 |
| `coverage.entries` | `security.coverage` | |
| `security.findingCount/severityCounts` | 同名 | |
| `libraries` | 同名 | 规则命中结果 |
| `limitations` | `limitations` + `security.limitations` | 两处合并 |
| `unavailableSections` | — | CLI 未产出的 GUI 分节，显式列出 |

## CLI 不产出的分节

`analysisRun`、`fieldStatus`、`platformFacts`、`signatureSummary`、`network`、`splitConsistency`、
`diagnostics`、`engineVersions`、`rulesVersions` —— 见 `cliUnavailableSections`。
CLI 没有「分析运行记录 / 字段三态 / 网络线索」这些概念，给空数组会让人误以为「查过但没有」，
所以这些键不出现，改由 `unavailableSections` 说明。

## 渲染格式

`--format report` 只产出 JSON。人读形式有两种，都读取同一份对齐结果：

- `--format markdown`：英文 Markdown；
- `--format html`：自包含单文件 HTML（样式内联、无外链），所有包内文本转义。

## 已知边界

- 两边仍是两套代码：映射不是共享实现，改字段时要同时改
  `lib/utils/analysis_report.dart` 与 `packages/app_analysis/lib/src/report_v14.dart`。
  共享的是契约层（`analysis_model` 的 `ReportSchema`：版本号、顶层键、CLI 缺失/额外键），
  `report_alignment_test` 断言「产出 ∪ 声明缺失」与契约键集自洽。
  收口计划见 `docs/plans/V3_REPORT_JSON_SHARED_PLAN.md`。
- **已知形状分歧（待 v15 统一）**：GUI 的 `limitations` 是字符串数组，CLI 是
  `{code, detail}` 数组。脚本需要按 code 分支，所以 CLI 保留对象；形状对照测试把
  这两条路径列为允许差异。
- 契约校验：`test/report_schema_validation_test.dart`（GUI 黄金样本）与
  `packages/app_analysis/test/report_schema_validation_test.dart`（真实夹具的 CLI 报告）
  用最小校验器逐层校验，`additionalProperties` 已收紧为 false。
- 形状对照：`packages/app_analysis/test/report_shape_parity_test.dart` 用
  `test/fixtures/report/golden_gui.json`（fixture APK 生成的 GUI 报告）比对共享分节的键路径。
  它已抓出并修掉两处真实漂移：`inputArtifact` 用 `size` 而非 `sizeBytes`、没有文件名；
  `application` 用 `label/packageName/versionName/versionCode` 而非
  `appName/packageId/version/buildNumber`。
- CLI 的 `security.evidence` 恒为空数组：`HeadlessAnalyzer` 目前不采集证据中心。
- HTML 报告只有 GUI 有；CLI 只有 JSON / report / SARIF / Markdown。
