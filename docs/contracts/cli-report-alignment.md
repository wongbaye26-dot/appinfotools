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
| `findings` | `security.findings` | 字段名一致；另带 `recommendation` / `limitation` / `messageCode` / `recommendationCode` / `limitationCode`（与 GUI 报告形状一致，供人读报告呈现建议与局限）与 `fingerprint`（CLI 门禁基线对比用，已在 `ReportSchema.cliExtraPaths` 声明） |
| `coverage.hasGaps` | `security.coverage[].status` | 与 `AnalysisCoverage.hasActualGaps` 同判据：`partial/notCovered/notScanned/failed` 为缺口 |
| `coverage.entries` | `security.coverage` | 另带 `note` / `noteCode` / `noteArgs`（覆盖说明，GUI 报告形状已有） |
| `security.findingCount/severityCounts` | 同名 | |
| `libraries` | 同名 | 规则命中结果。CLI 原始用 `identifiedSdks`、组条目 `{label, iconId, ruleId, count, hits}`；对齐报告映射为 GUI 形状：`identifiedSdkCount`，组条目只留 `label / iconId / ruleId / hits`（`hits` 必填，`count` 是 CLI 额外字段） |
| `secrets` | `secrets.matches` | CLI 的 `secrets` 是扫描摘要对象（`scanner` / `scannedEntries` / `matches`），对齐报告只取 `matches` 并转成 v16 要求的条目数组（`id` → `fingerprint`）；未扫时键不出现 |
| `vulnerabilities` | `vulnerabilities` | 两端同为 `{database, componentCount, hits}`；命中在 `hits` 里，HTML / Markdown 按 `hits` 渲染（兼容直接给数组） |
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
  与 GUI 导出（`lib/utils/html_report.dart`）**同一套章节与口径**，文案固定英文：
  头部（平台 / 文件 / 大小 / SHA-256 / 生成时间 / schema）、统计卡片（`p0+p1` 高危 /
  `p2+p3` 待复核 / 其余信息 / 覆盖缺口）、发现项表（Severity / Rule / Finding / Evidence，
  严重度徽标与配色、置信度文案、建议 / 验证路径 / 局限、证据最多 6 条 + 「N more」）、
  覆盖表（Dimension / Status / Covered / limit / Note，无法量化显示 `—`）、局限、
  能力视图（能力概览 + 能力聚合）、加固横幅、网络线索、结构证据、样式表与页脚。
  交互同样一致：目录锚点、`<details open>` 折叠小节、严重度筛选条（原生单选按钮 +
  `:checked ~`，无脚本、无外链；打印时隐藏目录与筛选条）。
  同一份 GUI 形状报告在英文界面下，GUI 导出与 CLI 渲染**逐字节一致**
  （`test/report_html_cli_parity_test.dart`）。CLI 独有的分节（Artifact 附加字段、
  权限、组件清单、漏洞匹配、敏感信息）追加在共享小节之后；CLI 没有数据的分节
  （`network`、`artifacts` / `loadGraph`、能力视图、加固横幅）整节不渲染，
  不拿空表假装「查过但没有」。

## 已知边界

- 两边仍是两套代码：映射不是共享实现，改字段时要同时改
  `lib/utils/analysis_report.dart` 与 `packages/app_analysis/lib/src/report_v14.dart`。
  共享的是契约层（`analysis_model` 的 `ReportSchema`：版本号、顶层键、CLI 缺失/额外键），
  `report_alignment_test` 断言「产出 ∪ 声明缺失」与契约键集自洽。
  收口计划见 `docs/plans/V3_REPORT_JSON_SHARED_PLAN.md`。
- **形状分歧已统一（v15 起）**：GUI 的 `limitations` 与 CLI 都是
  `{code, text}` 数组。CLI 保留对象是因为脚本按 code 分支；形状对照测试不再把
  这条列为允许差异。
- 契约校验：`test/report_schema_validation_test.dart`（GUI 黄金样本）与
  `packages/app_analysis/test/report_schema_validation_test.dart`（真实夹具的 CLI 报告）
  用最小校验器逐层校验，`additionalProperties` 已收紧为 false。
- 形状对照：`packages/app_analysis/test/report_shape_parity_test.dart` 用
  `test/fixtures/report/golden_gui.json`（fixture APK 生成的 GUI 报告）比对共享分节的键路径。
  它已抓出并修掉两处真实漂移：`inputArtifact` 用 `size` 而非 `sizeBytes`、没有文件名；
  `application` 用 `label/packageName/versionName/versionCode` 而非
  `appName/packageId/version/buildNumber`。
- CLI 的 `security.evidence` 恒为空数组：`HeadlessAnalyzer` 目前不采集证据中心。
- CLI 没有「分析运行记录 / 字段三态 / 网络线索 / 制品清单 / 加载图 / 能力视图」这些
  概念：`network` 等在 `unavailableSections` 里列出，`security.artifacts` / `loadGraph`
  为 null，能力视图是 GUI 渲染期字段（CLI 报告 JSON 不含）；HTML 报告里对应小节
  整节不出现（不是空表）。
- CLI 原始输出（`appinfotool.cli.v1`）由 `packages/app_analysis/test/cli_output_schema_test.dart`
  用真实夹具（带规则 + `--secrets`）按 `docs/contracts/appinfotool-cli-v1.schema.json` 逐层校验。
- CLI HTML 文案固定英文（不依赖 Flutter / slang），GUI HTML 跟随界面语言；两边共用
  同一套章节标记与口径，英文界面下输出逐字节一致。
- AAB（`.aab`）没有安全审计：对齐报告 `security: null`、`findings: []`、
  `coverage: {hasGaps: true, entries: []}`，并在 `limitations` 补 `report.security_not_analyzed`
  （与 GUI 的 `findingsJson(null)` / `coverageJson(null)` 同语义：没查 ≠ 没缺口）。
