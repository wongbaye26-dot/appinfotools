# AppInfoTool V3.0 开发进度表

更新：2026-12-30（Asia/Bangkok）
基线：`main @ 3a3aac3`（`v3.1.0-rc.22` tag = `3a3aac3`；`v3.1.0-rc.21` tag = `b324f3f`）
维护规则：**每完成一个子步骤就更新本表并提交**；状态只写实际证据，不写「预计完成」。

## 状态图例

| 标记 | 含义 |
| --- | --- |
| ✅ | 完成，有测试/命令证据 |
| 🟡 | 进行中 |
| ⬜ | 未开始 |
| ⛔ | 阻塞（外部条件） |
| ⏸️ | 暂缓（依赖未就绪） |

## 总览

| 阶段 | 内容 | 状态 | 出口物 | 门禁 |
| --- | --- | --- | --- | --- |
| 0 | 基线审计 | ✅ | `docs/audit/APPINFOTOOL_V3_BASELINE_AUDIT.md`（`01971a2`） | 十项功能有状态与证据 |
| 1 | 分析基础设施 | ✅ | `docs/architecture/APPINFOTOOL_V3_ANALYSIS_ARCHITECTURE.md` | 新模型可序列化；旧数据可读；ID 唯一 |
| 2 | F04 文件浏览器 + F01 敏感信息 | ✅ | 代码 + 样本回归 | 真样本命中；无明文落盘（F04 导出未做，见 2.2） |
| 3 | F02 SDK/隐私 + F03 SBOM | ✅ | 代码 + Schema 校验 | CycloneDX/SPDX 结构断言通过；SDK↔权限仍只做同视图聚合 |
| 4 | F05 深度差异 + F06 处置 | ✅ | 快照级对比 + SBOM 组件差异（版本 / 许可证，报告 v16） | 处置不污染原始结果；许可证声明仅来自包内清单，不是法律结论 |
| 5 | F07 API 调用关系 | ✅ | 类级调用图 + 敏感 API 归属 + 1 跳上游 + N 跳路径查询（2–4 跳，上限 6 跳） | 关系有证据、预算生效 |
| 6 | F08 离线漏洞情报 | ✅ | 本地 OSV 导入 + 版本历史/回滚 + Maven/npm/PyPI 坐标匹配 + 面板 | 未导入时必须显示「未检查」；未知版本不定性；CocoaPods 不在范围（无坐标来源）；CLI 暂无漏洞匹配 |
| 7 | F10 Profile 与自定义规则 | ✅ | 图形化规则编辑器 + 扫描器开关 + 规则文件导入导出 + 预置声明式规则模板库（8 条） | 规则不执行代码；模板只是声明式起点，加入后仍可编辑 / 停用 |
| 8 | F09 CLI / CI | ✅ | `packages/app_analysis`：`report`（v16）/ `cyclonedx` / `spdx` / `--secrets` / `--call-graph` / `--vuln` / `--ai` / `--fail-on` / `--baseline` | 调用图只输出摘要与 Top 30；门禁退出码 3，基线只报新增或升级 |
| 9 | 集成 / 跨平台 / 验收 | 🟡 | `APPINFOTOOL_3.1.0_RELEASE_ACCEPTANCE.md`（NO-GO） | 功能 9 项可用；平台实机、签名、发布流程未满足 |
| 10 | 3.1.0 AI Security Analyst + 批量分析 / CLI 门禁 | ✅ | 代码 + `APPINFOTOOL_3.1.0_COMPLETENESS_AUDIT_2026-12-17.md`（功能 93 / 质量 95 / 交付 55） | 真实模型端到端未验证；Windows 最大化闪退未实机确认 |

## 阶段 1 明细（分析基础设施）

| 步骤 | 内容 | 状态 | 证据 |
| --- | --- | --- | --- |
| 1.1 | 架构与模型口径文档 | ✅ | `docs/architecture/APPINFOTOOL_V3_ANALYSIS_ARCHITECTURE.md`（含 PURL/fingerprint/identity/PROFILE 决策） |
| 1.2 | `Component` + PURL 身份模型 | ✅ | `component.dart`；`test/v3/component_test.dart` 11 条 |
| 1.3 | Finding 稳定 fingerprint | ✅ | `finding_fingerprint.dart`；`test/v3/finding_fingerprint_test.dart` 7 条 |
| 1.4 | Artifact identity（artifactId / parentPath / archiveEntry） | ✅ | `ArtifactIdentity` + `ArtifactEntry.stableId`；`test/v3/artifact_identity_test.dart` 5 条 |
| 1.5 | Evidence 扩展（redactedValue / extractorId） | ✅ | 可选字段，旧构造不变；`test/v3/evidence_fields_test.dart` |
| 1.6 | ScanProfile / RulePack Schema + 校验器 | ✅ | `scan_profile.dart`（未知阶段/超预算整体拒绝）；`test/v3/scan_profile_test.dart` 7 条 |
| 1.7 | 结果持久化与迁移（run 目录结构化） | ✅ | `AnalysisRun.model` 可选键 + 旧 run 无该键可读；索引 schema 不动（`indexSchemaVersion=2` 保持） |
| 1.8 | UI / CLI 复用点验证（无头分析入口） | ⏸️ | 模型层已纯 Dart（`dart test` 可跑）；`getApkInfo` 仍依赖 Flutter，无头入口留给阶段 8，见架构文档 §2 |

阶段 1 命令证据（2026-11-28）：

```
cd packages/analysis_model && dart test            # 183 passed（阶段 1 新增 35 条）
cd packages/analysis_model && dart analyze          # No issues found
flutter analyze                                     # No issues found
flutter test test/analysis_run_test.dart            # 12 passed
```

## 阶段 2 明细（F04 + F01）

| 步骤 | 内容 | 状态 | 证据 |
| --- | --- | --- | --- |
| 2.1 | 虚拟归档文件系统（复用 `ApkReader` / `ZipHelper` + 预算） | ✅ | `archive_safety/lib/src/file_tree.dart` + `lib/utils/package_archive_tree.dart`（嵌套条目读取走同一 budget ledger） |
| 2.2 | 文件树 / 搜索 / 筛选 / 导出 | ✅ | 树/搜索/预览 + 预览对话框内「导出条目」（`readAll` + FilePicker，整条写盘） |
| 2.3 | 文本 / Hex / 图片查看器 | ✅ | |
| 2.4 | `SecretMatch` 模型 + 规则库（格式/上下文/校验） | ✅ | `secret_{match,rules,scanner}.dart`（8 条规则）+ `lib/utils/secret_scan_service.dart`（文本条目 400 条上限、DEX 8 个/8 MiB、总 12 MiB） |
| 2.5 | 脱敏管道与显式查看流程 | ✅ | 脱敏在模型层；「显式查看」需二次确认、按值哈希重扫核对（`revealPlaintext`），不缓存明文 |
| 2.6 | 敏感信息 UI + 报告节 | ✅ | 独立 Tab + schema v12 `secrets` 节（JSON/Markdown 只写脱敏值） |
| 2.7 | 安全设计评审（明文不落盘/不入日志） | ✅ | `test/secret_policy_test.dart` 钉住键集与脱敏；评审结论写进阶段 2 报告 |

## 阶段 3 明细（F02 + F03）

| 步骤 | 内容 | 状态 | 证据 |
| --- | --- | --- | --- |
| 3.1 | Android SDK → `Component` 映射（复用 LibChecker/LibraryReport） | ✅ | `lib/utils/component_catalog.dart`：`ruleMatch` + `confidence.low` + 规则证据；组件 id 稳定 |
| 3.2 | iOS framework 身份识别（bundle id / 版本，可证实才填） | ✅ | 解析期记录 `IosNestedBinary.bundleIdentifier/shortVersion` → `IosComponentCatalog` |
| 3.3 | `PrivacySignal` 与 SDK↔权限↔API↔网络关系 | ✅ | `PrivacyInventory` 聚合权限风险 + SDK + iOS 用途声明；**有意边界**：只做同视图聚合，不做因果归因 |
| 3.4 | SBOM 生成器（CycloneDX 先行） | ✅ | `lib/utils/sbom_builder.dart` + 导出对话框新增 SBOM 格式；3 条单测 |
| 3.5 | SPDX 输出 | ✅ | `lib/utils/spdx_builder.dart`（SPDX 2.3 JSON），与 CycloneDX 共用 Component |
| 3.6 | Schema 校验测试 | ✅ | `test/sbom_builder_test.dart`、`test/spdx_builder_test.dart` 结构断言；未接官方 schema 校验器（离线、无新依赖） |
| 3.7 | SDK / Privacy / SBOM UI | ✅ | 隐私概览卡 + 库识别 Tab + SBOM Tab（识别/置信度列、详情、直接导出 CycloneDX/SPDX） |

## 阶段 7 明细（F10 部分：扫描配置 + 自定义规则）

| 步骤 | 内容 | 状态 | 证据 |
| --- | --- | --- | --- |
| 7.1 | `CustomRule` 模型（file_path / text_content / permission / native_library） | ✅ | `packages/analysis_model/lib/src/v3/custom_rule.dart`：kind/severity/category 容错解析，正则校验，`CUSTOM-<id>` 命名空间 |
| 7.2 | 自定义规则扫描器（预算内、只读） | ✅ | `lib/utils/custom_rule_scanner.dart`：文本 200 条 / 单条 512 KiB / 总 8 MiB，每条规则最多 10 条证据；坏正则进 `skippedRules` 不静默 |
| 7.3 | 配置持久化与导入导出 | ✅ | `lib/utils/scan_profile_store.dart`：`scan_profiles.json`（先写 `.tmp` 再 rename），按 id 合并导入，坏文件回落默认 |
| 7.4 | 设置页「扫描配置」卡 | ✅ | 当前配置下拉、规则列表与启停、导入/导出/删除；i18n 18 键 ×6 语言 |
| 7.5 | 规则结果接入安全审计与报告 | ✅ | 解析成功后按当前配置补扫，`SecurityAnalysisResult.withFinding` 合并；发现项随 schema v13 报告导出 |
| 7.6 | 规则编辑器（图形化） | ✅ | `CustomRuleEditorDialog` + 设置页增删改；`test/custom_rule_editor_test.dart` 2 passed |
| 7.7 | Profile 影响扫描器开关与预算 | ✅ | `ScanProfileBundle.disabledStages`（secrets/dexGraph/vulnerabilities/sdk/sbom）真实跳过；`test/scan_profile_store_test.dart` +2 | 当前配置只承载自定义规则；扫描器开关仍由设置页控制，避免两处开关互相矛盾（见 `scan_profile_store.dart` 注释） |
| 7.8 | 预置规则模板库（F10 补充） | ✅ | `packages/analysis_model/lib/src/v3/custom_rule_templates.dart`（8 条声明式模板，覆盖 text_content / file_path / native_library / permission）+ `lib/widgets/rule_template_dialog.dart` + 设置页「规则模板」入口；六语言 `rules` 分组 21→45 键；`test/rule_template_dialog_test.dart` 4 passed、`custom_rule_templates_test.dart` 5 passed | 模板只是起点（仍走 `CustomRule.validate()`，不执行代码）；按 id 覆盖不重复，已在配置中的模板有标记 |

阶段 7 命令证据（2026-11-28）：

```
cd packages/analysis_model && dart test            # 187 passed（+4 条 CustomRule）
flutter test test/custom_rule_scanner_test.dart    # 3 passed
flutter test test/scan_profile_store_test.dart     # 5 passed
flutter analyze                                    # No issues found
flutter test                                       # 2074 passed / 20 skipped
```

## 阶段 4 明细（F05 + F06）

| 步骤 | 内容 | 状态 | 证据 |
| --- | --- | --- | --- |
| 4.1 | 基于 AnalysisRun 的对比输入（不再依赖会话缓存） | ✅ | `lib/utils/run_comparison.dart` 读 snapshot，不重新解析；历史页选两条 run 对比 |
| 4.2 | Artifact / SDK / Evidence / Coverage / SBOM 差异 | ✅ | Artifact（逐文件 kind 变化）/ SDK / 发现 / 覆盖 / 事实已做；SBOM 组件级（版本 / 许可证声明）差异已做（`run_comparison.dart` 把许可证变化记 modified） |
| 4.3 | 对比状态语义（added/removed/modified/unknown/notComparable） | ✅ | `RunChangeKind` + `comparable/notComparableReason`（快照缺失 / 包名不同） |
| 4.4 | `FindingDisposition` 模型 + 审计历史 | ✅ | `lib/utils/disposition_store.dart`（`dispositions.json`，跨会话；只存指纹与结论） |
| 4.5 | 处置 UI + 重扫匹配 | ✅ | 发现卡菜单三态 + 清除；`FindingIdentity` 指纹（不含归档路径，跨版本稳定） |
| 4.6 | 报告同时展示原始结果与处置 | ✅ | 报告 schema v13：JSON `dispositions` + Markdown 「误报处置」小节（含「处置不等于已修复」） |
| 4.7 | 许可证清单（F05 数据源） | ✅ | `packages/apk_parser/lib/src/content/maven_manifest.dart`（`pom.xml` `<licenses>`）、`npm_manifest.dart`（`license` / `licenses`）、`pypi_metadata.dart`（`License-Expression` / `License` / `Classifier`）→ `ManifestComponentCatalog`；组件 `licenses` 进 CycloneDX `licenses[].license.name`、SPDX `licenseDeclared`、SBOM 面板 / 详情弹窗、Markdown 报告、CLI `packages` 与 SBOM 导出；文案明确「声明不是法律结论」 |

## 阶段 5–8 明细

| 步骤 | 内容 | 状态 | 证据 |
| --- | --- | --- | --- |
| 5.1 | 敏感 API 分类库 + 通用调用图模型 | ✅ | `sensitive_api_catalog.dart` 17 类 22 条规则（类+方法匹配），`DexCallGraph.sensitiveHits` 聚合到调用者类； `packages/apk_parser/lib/src/dex/dex_call_graph.dart`：类级边 + 调用点数，走 `DexMethodBodies.walk` 的 `onCallSite`；上限 `maxCallSites 2000000` / `maxEdges 200000`，自环不建边 |
| 5.2 | 图查询 / 深度与节点限制 / UI | ✅ | `DexCallGraphPanel`：类搜索、调用者/被调用者（限 50）、截断提示、敏感调用标记与筛选；敏感命中带方法名与 1 跳上游（`DexUpstreamCaller`）；**N 跳路径查询**：`DexCallGraph.findPaths` 逐层加深（最短优先）、简单路径防环、条数与展开预算（超限置 `truncated`），详情弹窗支持 2 / 3 / 4 跳与目标类输入 |
| 5.2b | iOS 调用关系（Mach-O 直接调用 + 敏感导入） | ✅ | `packages/ipa_parser/lib/src/security/ios_call_graph.dart`：扫 `__TEXT,__text` 的 ARM64 `BL` / `B`，用 `LC_FUNCTION_STARTS` 建函数表；目标越界记未解析、超预算标记截断；`ios_sensitive_api_catalog.dart` 17 条导入符号规则；`IosCallGraphPanel` 接入 iOS「调用关系」Tab；**N 跳路径查询**：`IosCallGraph.findPaths` 逐层加深（最短优先）、简单路径防环、条数与展开预算（超限置 `truncated`），函数详情弹窗支持 2 / 3 / 4 跳与目标函数名/地址输入。限制：ObjC 消息派发 / Swift witness table 静态不可见；真实 IPA 样本未跑（无可用分发包），仅合成指令单测 + 面板 widget 测试 |
| 6.1 | 组件身份 → PURL → OSV 导入 | ✅ | |
| 6.2 | 版本范围比较 + 匹配置信度 | ✅ | |
| 6.3 | 本地库版本化 / 更新 / 回滚 | ✅ | 已由 6.9 覆盖：版本快照 `versions/<id>.json` + `osv.versions.json`，最多保留 5 版，设置页历史版本可回滚 |
| 7.1 | Profile Schema + 预设 Profile | ✅ | |
| 7.2 | 规则 Registry + 声明式匹配器（正则安全） | ✅ | |
| 7.3 | Rule Pack 导入/导出/校验 + UI | ✅ | |
| 8.1 | `packages/app_analysis`（无头编排） | ✅ | |
| 8.2 | CLI executable + 退出码 + JSON/SARIF | ✅ | |
| 8.3 | GitHub Actions / GitLab CI 示例 | ✅ | |

### 阶段 5 之后补强：IPA 分析深度

| 项 | 状态 | 说明 |
| --- | --- | --- |
| IPA 签名面板（结构化） | ✅ | 材料 / 描述文件 / 授权项 / 证书链四类分开呈现；含过期与分发类型 |
| ATS 概览卡 | ✅ | `NSAllowsArbitraryLoads` 与域名例外只按声明展示，不判定漏洞 |

## 阶段 9 明细（验收）

| 步骤 | 内容 | 状态 | 证据 |
| --- | --- | --- | --- |
| 9.1 | 十大功能集成回归 | 🟡 | 自动化侧已覆盖（根测试 2,332 条 + 9 子包 1,043 条）；三平台实机回归见 9.3 / 9.4 |
| 9.2 | 样本矩阵（APK/IPA/多 DEX/Native/SDK/敏感/漏洞/超大） | 🟡 | 公开样本（`test/samples/manifest.json`：F-Droid / FFUpdater 两个 APK + iSH.ipa 一个 iOS 真实包，均有发现项与覆盖维度全量基线）+ 合成夹具覆盖 APK/IPA/多 DEX/Native/SDK/敏感/漏洞；超大 / 加固 / 重签样本需外部提供 |
| 9.3 | 三平台构建 + 实机运行 | ⛔ | 需 Windows/Linux 机器 |
| 9.4 | iOS 真机安装 E2E | ⛔ | 需设备与描述文件 |
| 9.5 | 性能 A/B（2.11.x vs 3.0） | 🟡 | macOS 基线已记：`docs/plans/2026-12-20-perf-baseline-macos.md`（9.6 MB 样本 getApkInfo 1617–1708 ms / 解析端到端 621 ms）；v2.11.0 侧因 Flutter 3.50.2 下依赖解析失败未跑，Windows 无数字 |
| 9.6 | 验收报告 GO/NO-GO | ✅ | |

## 阶段 6 明细（F08 离线漏洞情报，本地版）

| 子步骤 | 状态 | 证据 |
| --- | --- | --- |
| 6.1 OSV 解析（数组 / `{"vulns":[…]}` / NDJSON） | ✅ | `packages/analysis_model/test/v3/vulnerability_test.dart` 5 passed |
| 6.2 版本区间匹配（introduced / fixed / last_affected / versions） | ✅ | 同上（边界：含 introduced、不含 fixed） |
| 6.3 只匹配有版本的组件；Maven `group:artifact` → purl | ✅ | `VulnerabilityScanner` 跳过无版本坐标 |
| 6.4 本地存储（导入/清除/重载） | ✅ | `test/vulnerability_store_test.dart` 10 passed |
| 6.5 分析页展示（未导入=「未检查」，导入后列命中） | ✅ | `test/vulnerability_panel_test.dart` 3 passed + `vulnerability_scanner_test.dart` 2 passed |
| 6.6 设置页导入/清除入口 | ✅ | `settings.vulnerability_library` 卡片 |
| 6.7 在线查询 / 内置 CVE 库 | ⛔ | 设计上不做：只支持用户导入的本地数据 |
| 6.8 OSV 之外的格式（NVD/CVSS 完整字段） | ✅ | OSV 补全 `references` / `published` / `modified` / `withdrawn` 与多版本 CVSS（取最高版本）；NVD JSON 2.0 / 1.1 解析为富化记录（不参与坐标匹配，CPE 不映射 purl），按 id / CVE 别名补全命中的 CVSS 基础分（仅采用数据源 `baseScore`，向量不一致不采用）、等级、引用与时间；设置页单独导入 `nvd.json`；面板 / JSON / Markdown / CycloneDX `ratings.score` / CLI `--vuln-nvd` 同步；`vulnerability_test.dart` +5、`vulnerability_store_test.dart` +2、`vulnerability_scanner_test.dart` +1、`vulnerability_panel_test.dart` +1、`vulnerability_cli_test.dart` +1 |
| 6.9 漏洞库版本化与回滚 | ✅ | `lib/utils/vulnerability_store.dart`：每次导入存 `versions/<id>.json` 快照 + `osv.versions.json` 索引（来源、时间、条数、sha256），最多保留 5 版，原子写盘；`rollbackTo` 先校验快照、失败保留活动库；`clear` 只移除活动库、保留快照可回滚；设置页新增「历史版本」行（活动标记 / 恢复 / SnackBar），并在 `initState` 加载已有漏洞库；六语言 `settings` 组 +7 键；`test/vulnerability_history_settings_test.dart` 1 passed |

## 阶段 8 明细（F09 无头分析 / CLI）

| 子步骤 | 状态 | 证据 |
| --- | --- | --- |
| 8.1 `packages/app_analysis` 纯 Dart 包（`HeadlessAnalyzer.analyze`） | ✅ | `dart analyze packages/app_analysis` 无问题；`dart test` 3 passed |
| 8.2 对等性：清单/权限/组件/安全审计/库识别/证书字段 | ✅ | F-Droid 31/29/45、FFUpdater 20/16/38 与 GUI harness 一致（见阶段报告 §4） |
| 8.3 输出契约 `appinfotool.cli.v1` | ✅ | `docs/contracts/appinfotool-cli-v1.schema.json`（补 `packages` / `secrets` / `vulnerabilities` / `callGraph` 字段说明）；`cli_output_schema_test.dart` 用真实夹具带规则 + `--secrets` 按契约逐层校验 |
| 8.4 XAPK/APKM 内层 `base.apk` | ✅ | 同一入口自动取内层 |
| 8.5 `.ipa` 无头分析 | ✅ | 静态事实 + 证书链 + iOS 安全审计（`IpaAnalysisReader` 已移入 `ipa_parser`，GUI/CLI 共用；嵌套二进制、布局、制品清单、加载链、封印校验、隐私审计）；不做签名验证（`test/pipeline_ipa_test.dart` 3 passed） |
| 8.6 CLI 与 GUI 报告格式统一 | ✅ | `--format report` 与 GUI 同 schema v16（`ReportSchema.version = 16`）；AI 附录只进 MD / HTML，JSON 故意不混入（走独立 `ai-report-1` 契约） |
| 8.7 Windows / Linux 实机验证 | ⛔ | 本机只有 macOS |
| 8.9 CLI `.ipa` 接入 iOS 安全审计 | ✅ | `packages/ipa_parser/lib/src/ipa_analysis.dart`（原 `lib/ipaparser/ipa_analysis.dart` 改为 re-export）+ `pipeline.dart` 的 `_analyzeIpa` 复用 `IpaAnalysisReader.analyze` 并输出 `_securityJson`（findings/coverage/limitations/fingerprint）；`sun_signed.ipa` 17 条发现、`wnsr_signed.ipa` 16 条发现，CLI `--ai` 对 IPA 不再 `no_evidence`；`pipeline_formats_test` 断言同步 |
| 8.20 公开 iOS 真实样本（iSH.ipa）与样本链修复 | ✅ | `test/samples/manifest.json` 新增 iSH 1.3.2（GPL-3.0-or-later，4.0 MB，9 条发现项 + 12 个覆盖维度全量基线），CI External samples 自动覆盖 `android,ios`；修复样本脚本丢掉 `IpaSecurityReady` 导致 iOS 基线恒空；`real_samples_ui_test` 两条过时断言按现 UI 修正；`IosSignaturePanel` 补回验证失败的提示与原始输出（+3 条测试）；`security_baseline_test` 支持公开样本子集 + 新增 iSH 基线；探针输出 `evidenceSources` |
| 8.19 差异报告 HTML 导出 | ✅ | `DiffReport.renderHtml` 自包含单文件（与单包报告共用 `HtmlReport.styleSheet`、目录锚点、`<details>` 折叠；无脚本无外链），内容与 Markdown 同源；`ExportDiffDialog` 新增 `HTML`（`DiffExportFormat.html`）；六语言 `diff` 新增 3 键（各 2,384 键）；`diff_report_test.dart` 17 → 25 条 |
| 8.18 SARIF 级别修复与信息增强 | ✅ | `_level` 按引擎枚举 `p0..p3 / info / unknown` 映射（p0/p1 → error、p2 → warning、p3/info/unknown → note；此前真实发现全落 `note`）；`informationUri` 改为当前仓库；规则补 `help` / `defaultConfiguration` / `tags`；结果补 `partialFingerprints` 与建议 / 局限 / 编码 / 证据来源（缺失不写空字段）；`sarif_test.dart` 3 → 7 条 |
| 8.17 真实样本覆盖维度基线 | ✅ | `test/samples/manifest.json` 新增 `expectedCoverage`（每样本 18 个维度的 `id / status / covered / limit` 全量快照）；`sample_manifest.dart` 新增 `ExpectedCoverage` + `compareCoverage`（按 id 对齐）；`sample_regression_test.dart` 断言一致；探针同时打印覆盖基线；`sample_manifest_test.dart` 9 → 16 条 |
| 8.16 CLI 原始输出契约校验 | ✅ | 新增 `packages/app_analysis/test/cli_output_schema_test.dart`（真实夹具带规则 + `--secrets` 走 `appinfotool-cli-v1.schema.json`）；契约补 `packages` / `secrets` / `vulnerabilities` / `callGraph` 说明 |
| 8.15 CLI AAB（`security: null`）报告修复 | ✅ | `report_v14.dart`：`security == null` 时 `findings: []`、`coverage: {hasGaps: true, entries: []}` 并补 `report.security_not_analyzed` 局限（此前给 null 违反 v16 且把「没查」读成「没有」）；`report_markdown.dart` 在 `security: null` 时写「Security audit was not performed for this package.」；`report_schema_validation_test` / `report_markdown_test` / `report_html_test` 各 +1 |
| 8.14 CLI 形状对照加固 | ✅ | `ReportSchema.cliExtraPaths` 补 `findings[].fingerprint`；`report_shape_parity_test.dart` 新增真实夹具（带规则）的键路径子集回归（合成输入漏掉真实解析才有的 fingerprint 等键；+1 共 4 条） |
| 8.13 CLI `libraries` 形状对齐 | ✅ | `pipeline.dart` `_groups` 补 `hits`（GUI 形状，保留 `count`）；`report_v14.dart` `_alignedLibraries` 把 `identifiedSdks` → `identifiedSdkCount`、组条目只留 `label / iconId / ruleId / hits`；CLI HTML / Markdown Hits 列优先 `hits` 长度；`report_schema_validation_test.dart` 补带规则（libraries 非空）与组条目映射两条（共 4 条） |
| 8.12 CLI 报告形状修复与 Markdown 补齐 | ✅ | `report_v14.dart` 的 `secretsOf` 把 CLI `secrets` 摘要（`matches`）规整为 v16 命中数组（`id` → `fingerprint`）；`ReportHtml` 漏洞 / 敏感信息分节兼容 `vulnerabilities.hits` / `secrets.matches`（此前按数组读导致真实 `--vuln` / `--secrets` 输出整节不显示）；`ReportMarkdown` 补建议 / 局限小节、覆盖 `Note` 列、Vulnerabilities 与 Secrets 小节；`report_markdown_test.dart` 3 → 6、`report_schema_validation_test.dart` +1（带 `--secrets` / `--vuln` 的 v16 校验） |
| 8.11 HTML 报告交互增强（GUI + CLI） | ✅ | 目录锚点（`<nav class="toc">` 只列实际渲染的小节）、`<details class="section" open>` 折叠小节、发现项严重度筛选条（原生单选按钮 + `:checked ~` 选择器，行带 `data-sev`）；无脚本、无外链，打印时隐藏目录与筛选条；六语言新增 `html_report.filter_all`（2,377 → 2,378 键）；`test/html_report_interaction_test.dart` +3、`report_html_test.dart` 13 → 18 条；英文界面下 GUI 与 CLI 仍逐字节一致 |
| 8.10 CLI `--format html` 与 GUI 报告对齐 | ✅ | `packages/app_analysis/lib/src/report_html.dart` 重写为 GUI 导出报告的英文版（同章节 / 同表头 / 同卡片口径 / 同样式表 / 同页脚；能力视图 / 加固横幅 / 网络线索 / 结构证据在字段存在时渲染，CLI 无数据的分节整节不出现）；`pipeline.dart` 的 `_securityJson` 补 `recommendation` / `limitation` / `messageCode` / `recommendationCode` / `limitationCode` 与覆盖 `note` / `noteCode` / `noteArgs`；新增根测试 `report_html_cli_parity_test.dart`（同一份 GUI 形状报告英文界面下两边输出逐字节一致），`report_html_test.dart` 4 → 13 条 |
| 8.8 CLI `--ai` 证据包形状兼容修复 | ✅ | `packages/app_analysis/lib/src/ai_cli.dart`：同时接受 `HeadlessAnalyzer` 原始输出（`security.findings` / `security.coverage` 列表 / `secrets.matches[].location` / `file.sha256`）与 GUI 报告形状；修复前真实 APK（27 条发现）只产出 1 条证据，修复后 28 条 / 2 批 / 3,573 估算 tokens；`ai_cli_test.dart` +1（4 passed）；本地探针 `tool/perf_probe_ai_evidence_test.dart` + 基线 `docs/plans/2026-12-18-ai-evidence-baseline.md`（仅本地准备阶段） |

## 阶段 10 明细（3.1.0 AI Security Analyst + 批量分析 / CLI 门禁）

| 子步骤 | 状态 | 证据 |
| --- | --- | --- |
| 10.1 Provider 层（OpenAI / DeepSeek / Gemini / 通义 / 兼容） | ✅ | `packages/ai_provider`（11 passed）；重试 / 429 / 超时 / 取消；零第三方 HTTP 依赖 |
| 10.2 证据包与引用校验 | ✅ | `packages/ai_evidence`（14 passed）；预算、去重、分批；伪造 / 跨批 / 跨样本引用拒绝 |
| 10.3 单包研判 / 双包对比 / iOS 重签名对比 | ✅ | `packages/ai_analysis`（25 passed）；契约校验 + 禁用定性词；真实加固 / 重签成对样本未验证 |
| 10.4 设置 / 任务 / 结果 UI + 历史持久化 | ✅ | `ai_run_store.dart`（`ai_runs/` 最多 50 条，先写 tmp 再 rename）；`ai_history_dialog.dart` |
| 10.5 报告格式（AI JSON / MD / HTML + 主报告附录） | ✅ | `ai-report-1` 契约；主报告 MD / HTML 可选追加 AI 附录，JSON 不混入 |
| 10.6 CLI `--ai` | ✅ | `--ai-format json/markdown/html`、`--ai-lang zh/en`；证据不足时打印拒绝，退出码 0 |
| 10.7 内置 Skills | ✅ | 7 个，CI 校验 S01–S10 |
| 10.8 批量分析页 | ✅ | `lib/pages/batch_page.dart` + `lib/utils/batch_analysis.dart`；导出 CSV / JSON / HTML；`securityUnavailable` 不折算成 0 条发现；**同源聚类** `clusterBatchSummaries`（同签名证书 / 同包名并查集，同包名不同签名标 `mixedSigners`），页面可切换分组视图，导出带组号 |
| 10.9 CLI 门禁 `--fail-on` / `--baseline` | ✅ | `packages/app_analysis/lib/src/gate_cli.dart`（9 passed）；退出码 1 / 2 / 3 实测生效 |
| 10.10 Key 进系统钥匙串 | ✅ | `flutter_secure_storage` 10.3.4 + `lib/utils/ai_credential_backend.dart`：macOS 登录钥匙串（`usesDataProtectionKeychain: false`）/ Windows Credential Manager / Linux libsecret；启动 `load()` 读回、`put/clear` 写穿，不可用时降级仅内存并在设置页提示；Linux 启动先探测会话总线 `org.freedesktop.secrets` 是否有 owner，没有则不调用插件（避免 `flutter_secure_storage_linux 3.0.3` 在无 keyring 环境抛未捕获 `LibsecretError` 终止进程）；`ai_provider_settings_test.dart` +3、`ai_key_settings_test.dart` +2、`ai_credential_backend_test.dart` +5；设置页 AI 区按钮行改 `Wrap` 修两列网格溢出 |
| 10.11 真实模型端到端 | ❌ | 无真实 Key 成功 / 失败 / 拒绝样本留档 |

阶段 10 命令证据（2026-12-17，`main @ f79b3ea`）：

```
flutter analyze --fatal-infos --fatal-warnings   # No issues found
dart format --output=none --set-exit-if-changed  # 706 files, 0 changed
flutter test                                     # 2181 passed / 25 skipped
9 个子包 dart analyze + dart test                 # 964 passed / 3 skipped（合计 3145 / 28）
```

## 阶段 11 明细（网络线索去混淆）

| 步骤 | 内容 | 状态 | 证据 |
| --- | --- | --- | --- |
| 11.1 | URL / 域名去混淆候选 | ✅ | `packages/analysis_model/lib/src/network_deobfuscation.dart`：`NetworkDeobfuscator` 对 DEX / Mach-O 字符串做 base64 / base64url / hex / 整串反转单层解码，解码结果必须整体是 URL 或主机名；候选与字面线索严格分开（`NetworkFacts.derivedClues`），带编码方式、来源路径与原串片段；Android / iOS 审计接入，网络线索卡与弹层单列，JSON `network.derivedClues`、Markdown / HTML 报告单列；预算 60 条 / 20000 次尝试，超限置 `truncated`；文案明确「只是候选，不代表运行时访问」 |

## 最新全量门禁（2027-01-02，公开 iOS 样本接入后）

```
flutter analyze --fatal-infos --fatal-warnings   # No issues found
dart format --output=none --set-exit-if-changed  # 742 files, 0 changed
flutter test                                     # 2332 passed / 25 skipped
9 个子包 dart analyze + dart test                 # 1043 passed / 3 skipped（合计 3375 / 28）
i18n 六语言                                       # 各 2384 键
```

## 变更记录

| 日期 | 变更 | 提交 |
| --- | --- | --- |
| 2026-11-28 | 阶段 0 审计完成 | `01971a2` |
| 2026-11-28 | 建立进度表（本文件） | 待提交 |
| 2026-12-17 | 补齐阶段 10（3.1.0 AI + 批量分析 + CLI 门禁），修正 7.6 / 8.6 状态与基线 | `f79b3ea` |
| 2026-12-17 | 网络线索去混淆候选（base64 / base64url / hex / 反转） | `881a961` |
| 2026-12-17 | 许可证清单（Maven/npm/PyPI 声明）、SBOM/面板/报告/差异接入 | `b045a6d` |
| 2026-12-17 | 预置声明式规则模板库（F10 补充，8 条模板 + 设置页入口） | `98f9b62` |
| 2026-12-17 | 离线漏洞库版本化与回滚（F08 补齐，快照 + 设置页历史版本） | `1ea88c1` |
| 2026-12-17 | 文档纠偏：验收记录与审计补记对齐到 rc.17 之后 main（计数与已解决项） | `4684448` |
| 2026-12-18 | CLI `--ai` 证据包形状兼容修复 + AI 本地取证探针与基线 | `498609b` |
| 2026-12-18 | CLI `.ipa` 接入 iOS 安全审计（IpaAnalysisReader 移入 ipa_parser 共用） | `b4901bf` |
| 2026-12-18 | 漏洞库完整 CVSS 字段与 NVD 富化（NVD 2.0/1.1、设置页导入、面板/报告/SBOM/CLI） | `48f27ca` |
| 2026-12-18 | 发布 `3.1.0-rc.18`（CHANGELOG 归档 + 版本号/README 同步） | `458c284` |
| 2026-12-18 | 文档：记录 3.1.0-rc.18 发布与标签信息 | `3488e3d` |
| 2026-12-18 | 修复漏洞库历史回滚测试竞态（等 SnackBar 出现再断言）；CI 根测试失败写进注解 | `4c73cad` |
| 2026-12-18 | `v3.1.0-rc.18` 标签移到 `4c73cad` 重推；标签 run #413 成功，GitHub Release 已创建（Pre-release，5 个资产） | `4c73cad` |
| 2026-12-19 | 概览、分析页所有内容可单独复制（整页 `SelectionArea` + 关键字段一键复制按钮）；收紧 `CopyIconButton` 点击热区 | `56ccb9c` |
| 2026-12-19 | 发布 `3.1.0-rc.19`（CHANGELOG 归档 + 版本号/README 同步） | `194fe4f` |
| 2026-12-19 | 文档：记录 3.1.0-rc.19 发布与标签信息；标签 run #417 成功，GitHub Release 已创建（Pre-release，5 个资产） | `9da08ef` |
| 2026-12-20 | 概览页引擎表改读真实版本 / 基线库条数 / 报告 schema 版本；进度表状态清理 | `bede88f` |
| 2026-12-20 | 约束内升级直接依赖（crypto / material_ui / slang 4.19 等）；`build.yaml` 切 slang legacy 构建器 | `929e441` |
| 2026-12-20 | macOS 性能基线（9.5 部分）：9.6 MB 样本 getApkInfo 1617–1708 ms / 解析端到端 621 ms；v2.11.0 A/B 因依赖解析失败未跑 | `3ee0a4b` |
| 2026-12-20 | API Key 进系统钥匙串（flutter_secure_storage，10.10 ✅）；设置页 AI 区按钮行修溢出 | `68b3896` |
| 2026-12-20 | 修复 Linux 无 keyring 启动崩溃：钥匙串后端先探测 org.freedesktop.secrets，不可用时不调用插件（降级仅内存） | `2f0e9b6` |
| 2026-12-20 | Android 详情页新增「图标目录」卡片（候选路径 / 格式 / DPI，点击切换、可复制） | `d5da434` |
| 2026-12-20 | Android 与 iOS 共用 `IconCatalog`「图标目录」组件（同版式同位置；Android 单选可切换，iOS 图片标记不可切换，未解析条目带原因）；删除旧 iOS 文本卡与 Android 专属组件 | `dc3a396` |
| 2026-12-21 | 修复加固包解析失败：`archive` 4.0.9 fork → 4.7.1（本地头 extra 字段奇数长度 + 伪造加密位触发 `RangeError` 被判 `archive is corrupt`）；新增回归测试 | `4cc17d4` |
| 2026-12-21 | 发布 `3.1.0-rc.20`（CHANGELOG 归档 + 版本号/README 同步） | `9be26c7` |
| 2026-12-21 | 文档：记录 3.1.0-rc.20 发布与标签信息；标签 run #429 成功，GitHub Release 已创建（Pre-release，5 个资产） | `cc3948b` |
| 2026-12-23 | iOS 证据补强：新增 `ios.assets` 覆盖维度（`Assets.car` 声明 / 存在 / 解析状态，六语言说明 7 条）；疑似级发现按规则分组给出验证路径（卡片 + Markdown，可复制）；审计文档回归数字纠偏 | `ac8e0e1` |
| 2026-12-23 | iOS 调用关系补齐 N 跳路径查询（`IosCallGraph.findPaths` + 面板路径查询 UI + 六语言 9 键）；`ipa_parser` +5、面板 widget +2 测试 | `3db8730` |
| 2026-12-23 | HTML 报告补齐能力概览与本地化（`html_report.col_*` 12 键、发现正文/建议/验证路径/局限本地化、能力视图与 Markdown 共用 `capabilityGroups`）；JSON 契约不变；新增 `html_report_localization_test.dart` 6 条 | `effbf70` |
| 2026-12-24 | HTML 报告统计卡片口径修复（HIGH / REVIEW 读错键恒为 0）与细节本地化（`html_report.stat_*` 8 键、`<html lang>`、覆盖表维度/状态/说明/覆盖量、方法论局限小节、严重度 class 与置信度文案）；`html_report_localization_test.dart` 扩到 11 条并改为 await `setLocaleRaw` | `594a9eb` |
| 2026-12-24 | 批量分析 HTML 导出本地化（`batchSummaryToHtml` 接收 `Translations`，标题/表头/状态/聚类说明走 i18n，`<html lang>` 跟随语言包，六语言 6 个新键）；`batch_analysis_test.dart` +4 条本地化测试 | `e2d9404` |
| 2026-12-24 | 证据来源与网络线索类型 / 解码方式本地化（`evidenceSourceLabel` / `networkClueTypeLabel` / `networkDecodeEncodingLabel`，界面卡片 + Markdown + HTML，JSON 保留枚举名；六语言 `security` 段 +27 键）；`i18n_coverage_test.dart` +3、`html_report_localization_test.dart` +1、`network_clues_card_test.dart` +1 | `ff95ac8` |
| 2026-12-24 | Markdown 报告补齐档位 / 置信度 / 敏感信息类型本地化（新增 `SecurityLabelText` 唯一呈现实现，卡片/列表/HTML/Markdown/密钥面板共用；盗 U 等级走 `DetailRenderer.cryptoTheftLevelLabel`；敏感信息表格列标题走 i18n，六语言 +2 键）；新增 `security_label_text_test.dart` 4 条、`markdown_report_localization_test.dart` 4 条 | `19f23b1` |
| 2026-12-24 | 报告与历史页残留机器名 / 英文收尾（HTML 头部与批量 HTML 平台列、标题回退、Markdown iOS 图标配置摘要、盗 U 链 `rules` 与基线 `expected` / `actual` 标签、历史页运行状态走 `history.status_*`；六语言 `theft` +3 / `history` +6 键）；三个测试文件各 +1 条、批量测试补平台列断言 | `3d39700` |
| 2026-12-25 | 加固包范围横幅：检测到 `ANDROID-PACKER` 时安全页总览后挂 `SecurityNoticeBanner`、Markdown 安全章节开头引用块、HTML 统计下方 `.callout`，三处共用 `AnalysisReport.hardeningBanner`（只看 `ANDROID-PACKER`，不看弱加固线索）；`renderJson` 渲染副本挂 `hardeningBannerLocalized`；六语言 `security` +2 键（`packer_banner_title` / `packer_banner_body`）；`SecurityNoticeBanner` 新增可选 `icon`；新增 `android_packer_banner_test.dart` 3 条、两个报告测试各 +1 | `ae659f5` |
| 2026-12-25 | 发布 `3.1.0-rc.21`（CHANGELOG 归档 + 版本号/README 同步） | `b324f3f` |
| 2026-12-25 | 文档：记录 3.1.0-rc.21 发布与标签信息；标签 run #444 成功，GitHub Release 已创建（Pre-release，5 个资产：Windows Setup.exe / Windows zip / Windows thumbnail-selftest zip / macOS-universal.dmg / Linux AppImage）；同提交的 main 运行 #443 因 macOS runner 容量被取消（Quality / External samples / build-linux / build-windows 均 success） | `a88e7c5` |
| 2026-12-29 | 跨主题能力聚合：新增 `lib/utils/capability_aggregation.dart`（`aggregateCapabilities` + `capabilityLabel`），规则命中按能力归并（组合规则按 `sources` 精确归并、权限规则按短名、`isMeta` 排除、少于两项能力不渲染）；Markdown 在能力视图后输出表格、HTML 在能力概览后输出同一份（`renderJson` 渲染副本挂 `capabilityAggregate`，JSON 契约不变）、安全页总览卡新增能力 chip；六语言 `security` +21 键（4 个键 + `capabilities` 17 项）；新增 `capability_aggregation_test.dart` 7 条、`security_capability_chips_test.dart` 2 条 | `84cfa5e` |
| 2026-12-29 | CLI 形状对照加固：`cliExtraPaths` 补 `findings[].fingerprint`；`report_shape_parity_test.dart` 加真实夹具（带规则）回归（+1 共 4 条）；门禁 741 files / 2314 / 1035（合计 3349 / 28）/ 各 2381 键 | `79562e5` |
| 2026-12-29 | CLI `libraries` 形状对齐：`identifiedSdks` → `identifiedSdkCount`、组条目补 `hits` 去 `count`，带规则的对齐报告通过 v16 校验；`report_schema_validation_test.dart` 共 4 条；门禁 741 files / 2314 / 1034（合计 3348 / 28）/ 各 2381 键 | `8cefbcf` |
| 2026-12-29 | CLI 报告形状修复与 Markdown 补齐：`secrets` 摘要规整为 v16 命中数组、HTML 兼容 `vulnerabilities.hits` / `secrets.matches`、Markdown 补建议/局限/覆盖说明/漏洞/敏感信息小节；`report_markdown_test.dart` 3 → 6、`report_schema_validation_test.dart` +1；门禁 741 files / 2314 / 1032（合计 3346 / 28）/ 各 2381 键 | `fd9a458` |
| 2026-12-29 | 解析诊断严重度本地化：`AnalysisDiagnosticText.severity` 统一呈现（Markdown 诊断表 + 复制文本），稳定 code 保留、JSON 保留枚举名；六语言 `report.diagnostic_severity_*` 3 键（各 2381 键）；`analysis_diagnostic_text_test.dart` +1；门禁 741 files / 2314 / 1028（合计 3342 / 28） | `e73d474` |
| 2026-12-29 | HTML 报告交互增强：目录锚点 / `<details>` 折叠 / 严重度筛选（原生 HTML+CSS，无脚本无外链），GUI 与 CLI 同步；`html_report.filter_all` 六语言（各 2378 键）；新增 `html_report_interaction_test.dart` 3 条、`report_html_test.dart` 13 → 18 条；门禁 741 files / 2313 / 1028（合计 3341 / 28）/ 各 2378 键 | `e6e0cc0` |
| 2026-12-29 | CLI `--format html` 与 GUI 报告对齐：`ReportHtml` 重写为 GUI 英文版（头部 / 卡片分组 / 发现项 / 覆盖表 / 局限 / 能力视图 / 网络 / 结构 / 样式逐字节一致），CLI 独有分节追加在后；CLI JSON 补建议 / 局限 / 覆盖说明；新增 `report_html_cli_parity_test.dart`（1 条）、`report_html_test.dart` 4 → 13 条；门禁 740 files / 2310 / 1023（合计 3333 / 28）/ 各 2377 键 | `4223a2a` |
| 2026-12-29 | 真实样本期望结论基线：`test/samples/manifest.json` 新增 `expectedFindings`（ruleId + severity + confidence 全量快照，F-Droid 31 条 / FFUpdater 20 条）；`sample_manifest.dart` 新增 `ExpectedFinding` / `compareFindings` / `fromFile`；`sample_regression_test.dart` 断言真实样本发现项与基线多重集完全一致；新增本地探针 `tool/sample_baseline_probe_test.dart`；新增 `test/sample_manifest_test.dart` 9 条 | `a35b5b2` |
| 2026-12-30 | 更新 3.1.0 发布验收记录到 rc.21 之后 main（`main @ 30ed39b`）：补齐 rc.21 之后新增能力、回归数字（2,314 + 1,035 / 3,349、741 文件、各 2,381 键）、macOS runner 容量说明；结论仍 NO-GO（阻塞项不变） | `021d868` |
| 2026-12-30 | CLI 原始输出契约校验：新增 `cli_output_schema_test.dart`（真实夹具带规则 + `--secrets` 按 `appinfotool-cli-v1.schema.json` 校验）；契约补 `packages` / `secrets` / `vulnerabilities` / `callGraph` 字段；门禁 742 files / 2314 / 1039（合计 3353 / 28）/ 各 2381 键 | `a84fb47` |
| 2026-12-30 | CLI AAB（`security: null`）报告修复：`findings: []` / `coverage.hasGaps: true` / `report.security_not_analyzed` 局限；Markdown 不写「No findings.」；三个测试文件各 +1；门禁 741 files / 2314 / 1038（合计 3352 / 28）/ 各 2381 键 | `19d7dea` |
| 2026-12-30 | CI：`build-macos` 改用 `macos-15-intel`（`macos-latest` arm64 池多次排队约 15 分钟后被取消，累计 8 次）；run `52707741703` 五个作业全 success（build-macos 14 步，DMG 校验与启动冒烟通过） | `24ccf17` |
| 2026-12-30 | 发布 `3.1.0-rc.22`（CHANGELOG 归档 + 版本号/README 同步） | `3a3aac3` |
| 2026-12-30 | 文档：记录 3.1.0-rc.22 发布与标签信息；标签 run #464 成功，GitHub Release 已创建（Pre-release，5 个资产：Linux AppImage 13.6 MB / macOS-universal.dmg 37.6 MB / Windows Setup.exe 16.5 MB / Windows thumbnail-selftest zip 3.3 MB / Windows zip 19.1 MB）；同提交的 main 运行 #463 五个作业同样全 success（Quality / External samples / build-windows / build-macos / build-linux） | `16ff791` |
| 2026-12-31 | 真实样本覆盖维度基线（`expectedCoverage`，每样本 18 维度）+ SARIF 级别修复与信息增强（p0/p1 → error、p2 → warning、p3/info/unknown → note；旧仓库地址改当前；`help` / `partialFingerprints` / 建议局限与证据来源）；`sample_manifest_test.dart` 9 → 16、`sarif_test.dart` 3 → 7；门禁 742 files / 2321 / 1043（合计 3364 / 28）/ 各 2381 键 | `227010e` |
| 2027-01-02 | 差异报告 HTML 导出：`DiffReport.renderHtml`（自包含单文件、与单包报告共用样式与折叠交互、无脚本无外链）+ `ExportDiffDialog` 新增 HTML；六语言 `diff` 新增 3 键（各 2,384 键）；`diff_report_test.dart` 17 → 25 条；门禁 742 files / 2329 / 1043（合计 3372 / 28）/ 各 2384 键 | `c0b2752` |
| 2027-01-02 | 公开 iOS 真实样本（iSH.ipa）：样本清单新增 iOS 样本（9 条发现项 + 12 覆盖维度基线），修复样本脚本两阶段 IPA 安全审计收集、真实 IPA 界面测试两条过时断言、签名面板失败诊断与原始输出、安全语料基线公开样本子集；`ios_signature_panel_test.dart` 2 → 5 条；门禁 742 files / 2332 / 1043（合计 3375 / 28）/ 各 2384 键 | `2342bce` |
