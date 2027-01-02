# AppInfoTool 3.1.0 完成度审计（2026-12-17）

审计时间：2026-12-17（Asia/Bangkok）
基线：`main @ f7cbeda`，`pubspec.yaml version: 3.1.0-rc.16`
方式：只读检查 Git / 代码 / 测试 / CI / Release / 文档；不改功能代码。

## 1. 结论

| 维度 | 评分 | 判定 |
| --- | --- | --- |
| 功能完成度 | **93 / 100** | 解析、安全、V3 十项能力基本齐全；3.1.0 AI Analyst 约 90% |
| 工程质量 | **95 / 100** | analyze / format / 测试 / Skills / CI 全绿 |
| 交付就绪 | **55 / 100** | 只有预发布 rc.16；Windows 最大化闪退未解，实机验收未执行，文档版本漂移 |

**总判定：代码与功能达到 RC 水准；3.1.0 正式版 NO-GO。**

正式发布前必须解决或明确接受的四项：

1. Windows 最大化闪退（上游 `flutter/flutter#192220`，rc.16 的 UIA 屏蔽是实验性规避，未实机确认）；
2. Windows / Linux / iOS 真机人工验收全部未执行（清单 0/… 勾选）；
3. 真实模型端到端未验证（所有 Provider 测试为本地 mock，无真实 Key 调用记录）；
4. 文档版本漂移：README 仍写 `3.0.0-rc.3`，进度表与 3.1.0 验收记录停在 rc.2。

## 2. 可复现证据

| 项 | 结果 |
| --- | --- |
| `git status --short --branch` | 干净，`main...origin/main` 同步 |
| `flutter analyze --fatal-infos --fatal-warnings` | No issues found |
| `dart format --output=none --set-exit-if-changed $(git ls-files -co --exclude-standard '*.dart')` | 700 files，0 changed |
| 根 `flutter test` | **2,170 passed / 25 skipped** |
| 子包 `dart analyze` | 9 个包全部 0 issue |
| 子包 `dart test` | **955 passed / 3 skipped** |
| 合计 | **3,125 passed / 28 skipped** |
| Skills 校验 | S01 / S02 / S03 / S04 / S09 / S10 PASS |
| 多语言 | 6 个语言包各 2,165 键，缺失 0 / 多余 0 |
| 规模 | `lib/` 185 文件 / 63,891 行（不含 `lib/gen`）；`packages/` 269 文件 / 70,284 行；测试文件 237 个 |
| tag | `v3.1.0-rc.16` → `f7cbeda`，与 HEAD 一致 |
| Release | `v3.1.0-rc.16` 已发布，`prerelease=true`，5 个产物（Linux / macOS / Windows Setup / Windows zip / 缩略图自检） |
| 最新正式 Release | 仍为 `v2.11.0`（2026-11-28） |
| CI | `f7cbeda` 的 Quality / External samples / 三平台构建 / create-release 均 success |

子包明细：

| 包 | 通过 | 跳过 |
| --- | ---: | ---: |
| `ai_analysis` | 25 | 0 |
| `ai_evidence` | 14 | 0 |
| `ai_provider` | 11 | 0 |
| `analysis_model` | 209 | 0 |
| `apk_parser` | 325 | 2 |
| `app_analysis` | 35 | 0 |
| `app_icon_extractor` | 24 | 1 |
| `archive_safety` | 46 | 0 |
| `ipa_parser` | 266 | 0 |

## 3. 自上次审计（2026-12-06）以来的变化

| 上次发现 | 当前状态 | 证据 |
| --- | --- | --- |
| P1-3 AI 结果无历史 | ✅ 已解决 | `lib/utils/ai_run_store.dart`（`ai_runs/` 单条 JSON + 索引，最多 50 条，先写 tmp 再 rename）；`ai_history_dialog.dart`；`ai_run_store_test.dart` / `ai_history_list_test.dart` |
| P1-4 AI 报告缺 HTML | ✅ 已解决 | `bfbac62`；`lib/utils/html_report.dart` 接入 AI 研判 |
| P1-5 主报告不含 AI 段落 | ✅ 已解决（MD / HTML） | `4507647`；`AnalysisReport.render(aiAppendix:)`，导出对话框可选追加；JSON 故意不混入，AI 走独立 `ai-report-1` 契约 |
| P1-2 Windows 闪退 | ❌ 未解决 | rc.4–rc.15 全部规避无效；rc.16 改为实验性屏蔽 UIA（`windows/runner/flutter_window.cpp`），无实机结论；见 `docs/known-issues/WINDOWS_MAXIMIZE_CRASH.md` |
| P1-6 真实模型端到端 | ❌ 未验证 | 仍无真实 Key 调用记录；Stage 4 / Stage 8 报告明确写「未接真实模型」 |
| P1-7 Key 未进系统钥匙串 | ❌ 未解决 | `AiSessionCredentials` 是进程内 `Map<String, String>`，重启需重输；无 `flutter_secure_storage` |
| P2-8 文档漂移 | ❌ 未解决且加重 | README 写 `3.0.0-rc.3` / 2,140 tests；进度表基线 `rc.2`；3.1.0 验收记录仍是 `rc.2` |
| P2-9 F05 许可证差异缺数据源 | ❌ 未解决 | 全仓仅 `Component.licenses` 声明与报告读取，无 parser 填充 |
| P2-10 iOS 实机未验 | ❌ 未验证 | 人工验收清单未勾选 |
| P2-11 AI 性能/成本基准 | ❌ 未建立 | 无真实请求耗时 / token / 费用样本 |
| P2-12 未公证 / 未签名 | ❌ 未解决 | macOS ad-hoc；Windows 无 Authenticode |

新增能力：

- iOS 调用关系面板支持切换主可执行文件与内嵌动态库（`3350a4c`）。
- Flutter 升级到 3.50.2 并迁移 `material_ui`（`183bfa4`）。
- 崩溃诊断链路：阶段轨迹、原生轨迹文件、崩溃弹窗一键复制、上次崩溃自动回退软件渲染（rc.4 / rc.10 / rc.12 / rc.13）。

## 4. 模块完成度

### 4.1 解析与安全引擎

| 能力 | 状态 | 备注 |
| --- | --- | --- |
| APK / XAPK / APKM / APKS / AAB / IPA | ✅ | 纯 Dart 解析；加固包（零填充清单、伪加密位、ARSC 错位）有修复与回归 |
| 图标选择与渲染 | ✅ | 混淆资源名 / 无扩展名 / 本地文件头兜底；`Assets.car` deepmap2 仍约 50% 出图率（已知限制） |
| 签名读取与验签 | ✅ | v1 / v2 / v3 / v3.1 与 iOS 材料；真验签依赖 `apksigner` / `codesign` |
| 安全规则 | ✅ | Android 47 条 / iOS 44 条；Finding / Evidence / Artifact / LoadGraph / Coverage 齐全 |
| 敏感信息、SBOM、离线漏洞 | ✅ / 🟡 | 8 类敏感信息、CycloneDX / SPDX、本地 OSV 导入匹配可用；漏洞库版本化 / 回滚未做，CocoaPods 不在范围 |
| 调用关系 | ✅ / 🟡 | Android 类级调用图 + 敏感 API；iOS 主可执行文件与内嵌动态库切换；**N 跳路径查询未做** |
| 许可证差异（F05） | ⛔ | `Component.licenses` 无数据源，差异页没有许可证行 |

### 4.2 3.1.0 AI Security Analyst

| 能力 | 状态 | 备注 |
| --- | --- | --- |
| Provider（OpenAI / DeepSeek / Gemini / 通义 / 兼容） | ✅ | 零第三方 HTTP 依赖；重试 / 429 / 超时 / 取消 |
| Key 管理 | 🟡 | 仅内存，不落盘、不进报告；未接系统钥匙串 |
| 证据包 / 引用校验 / 脱敏 / 预算分批 | ✅ | 伪造、跨批、跨样本引用拒绝 |
| 单包研判 / 双包对比 / iOS 重签名对比 | ✅ | 契约校验 + 禁用定性词；真实加固 / 重签成对样本未验证 |
| 设置 / 任务 / 结果视图 | ✅ | 六族、严重度、置信度、证据索引 |
| 历史持久化 | ✅ | `ai_runs/` 最多 50 条，可回看 |
| 报告格式 | ✅ | JSON / Markdown / HTML；主报告 MD / HTML 可选追加 AI 附录 |
| CLI `--ai` | ✅ | `json` / `markdown` / `html`、`--ai-lang`、退出码语义 |
| 内置 Skills | ✅ | 7 个，S01–S10 校验通过 |
| 真实模型端到端 | ❌ | 无真实 Key 成功 / 失败调用记录 |
| 性能 / 成本基准 | ❌ | 无真实耗时 / token / 费用样本 |

### 4.3 交付与平台

| 项 | 状态 | 说明 |
| --- | --- | --- |
| 三平台 CI 构建 | ✅ | Windows / macOS / Linux 均 success |
| Windows 实机验收 | ❌ | 清单未执行；最大化闪退未解（rc.16 实验性 UIA 屏蔽未确认） |
| Linux 实机验收 | ❌ | 清单未执行 |
| iOS 真机安装 / 卸载 / 应用列表 | ❌ | 仅单测，无真机记录 |
| 签名 / 公证 | ❌ | macOS ad-hoc，Windows 未签名 |
| 文档一致性 | 🟡 | 6 语言完整；README / 进度表 / 验收记录版本滞后 |
| 官方基线库 | 🟡 | `official_baseline_v1.json` 仅 2 条 |

## 5. 发现清单

### P0（正式发布阻塞）

1. **Windows 最大化闪退未解决**：上游 `flutter/flutter#192220`，崩溃在 `flutter_windows.dll`。rc.16 屏蔽 UIA 是实验性规避，未实机确认；同时会让屏幕阅读器读不到界面（`APPINFOTOOL_UIA=1` 可恢复）。
2. **三平台实机验收未执行**：`docs/audit/APPINFOTOOL_2.11.1_MANUAL_ACCEPTANCE.md` 所有复选框为空；Windows / Linux / iOS 真机均无通过记录。

### P1（正式版前应处理）

3. **真实模型端到端未验证**：所有 Provider 测试为本机 mock；没有任何真实 Key 的成功 / 失败 / 拒绝样本留档。
4. **API Key 只存内存**：`AiSessionCredentials` 重启即失，未接系统钥匙串（A06 PARTIAL）。
5. **文档版本漂移**：
   - `README.md` / `README_en.md` 徽章与正文仍写 `3.0.0-rc.3`，测试徽章 `2,140`；实际 `3.1.0-rc.16`、根 2,170 + 包 955。
   - `docs/product/APPINFOTOOL_V3_PROGRESS.md` 基线 `rc.2`，未记录 3.1.0 AI 阶段；其中 7.6 行状态写 ✅ 但备注写「只支持 JSON 编辑」，与现有图形化 `CustomRuleEditorDialog` 矛盾。
   - `docs/audit/APPINFOTOOL_3.1.0_RELEASE_ACCEPTANCE.md` 基线 `rc.2`，未覆盖历史 / HTML / AI 附录 / rc.3–rc.16。
   - `docs/known-issues/WINDOWS_MAXIMIZE_CRASH.md` 影响版本写 rc.4–rc.15，未说明 rc.16 实验性规避的状态。
6. **最新正式 Release 仍是 v2.11.0**：3.1.0 只有 prerelease，用户从「latest」下载到的是 2.11.0，不是当前候选版。

### P2（可排期）

7. **F05 许可证差异缺数据源**：`Component.licenses` 无人填充。
8. **F07 N 跳路径查询未做**：调用图只有 1 跳上游。
9. **F08 漏洞库版本化 / 回滚未做**：`VulnerabilityStore` 只有导入 / 清除 / 读取。
10. **官方基线仅 2 条**；ΔRSS / 性能回归基线未建立（3.1.0 无 AI 性能基准）。
11. **macOS 未公证 / Windows 未签名**。
12. **本地产物滞后**：`dist/` 最新 macOS zip 为 rc.14，不是 rc.16。

## 6. 建议顺序

1. 先做文档纠偏：README / README_en 版本与测试数、进度表补 3.1.0 阶段、3.1.0 验收记录更新到 rc.16（半天内）。
2. 用真实 Key 对一份真实 APK 跑一次 AI 研判，把成功 / 拒绝 / 失败结果留档（转正式 GO 的硬条件）。
3. Windows 11 实机验证 rc.16 的 UIA 屏蔽是否解决最大化闪退；若仍崩，回退该实验或等待上游，并在 known-issues 更新版本范围。
4. 按 `APPINFOTOOL_2.11.1_MANUAL_ACCEPTANCE.md` 跑 Windows / Linux / iOS 真机清单并回填。
5. 决定 API Key 是否进系统钥匙串（需引入 `flutter_secure_storage` + Linux libsecret）。
6. 再评估 `v3.1.0` 正式 tag；在此之前保持 prerelease，避免用户从 latest 下载到未验证版本。

## 7. 未验证项（不得宣称）

- Windows / Linux 实机运行、文件关联、缩略图、最大化 / 缩放。
- iOS 真机安装 / 卸载 / 应用列表。
- 任何一家真实模型的端到端研判质量。
- 真实恶意样本 / 真实加固成对样本 / 真实重签 IPA。
- macOS 公证、Windows 代码签名。
- 3.1.0 AI 路径的性能、token 与费用。

## 8. 审计后补记（2026-12-17 晚）

> 以上第 1–7 节保留审计当时（`main @ f7cbeda`，`3.1.0-rc.16`）的快照，不改写。
> 审计后 `main` 已推进到 `3a3aac3`（`v3.1.0-rc.22` tag = `3a3aac3`；`v3.1.0-rc.21` tag = `b324f3f`）。
> 下列条目状态更新：

| 原条目 | 当前状态 | 证据 |
| --- | --- | --- |
| P2-8 文档漂移 | ✅ 已解决 | `25ce0d1` 对齐 README / 进度表 / 验收记录 / known-issues 到 rc.17；本次复核更新 README 计数徽章（3,231 / 2,223）与验收记录回归数字 |
| P2-9 F05 许可证差异缺数据源 | ✅ 已解决 | `b045a6d`；Maven `pom.xml` / npm `package.json` / PyPI `METADATA` 许可证声明进入组件、SBOM、面板、报告与差异 |
| F07 N 跳路径查询未做（第 5 节 #8） | ✅ 已解决 | `be276c2`；`DexCallGraph.findPaths` 1–6 跳路径查询与详情弹窗 |
| F08 漏洞库版本化 / 回滚未做（第 5 节 #9） | ✅ 已解决 | `1ea88c1`；版本快照 `versions/<id>.json` + `osv.versions.json`，最多保留 5 版，设置页「历史版本」可回滚 |
| 进度表 6.8 OSV 之外的格式（NVD/CVSS 完整字段） | ✅ 已解决 | OSV 补全 `references` / `published` / `modified` / `withdrawn` 与多版本 CVSS（取最高版本）；NVD JSON 2.0 / 1.1 解析为富化记录（不参与坐标匹配），设置页单独导入 `nvd.json`，按 id / CVE 别名补全命中的 CVSS 基础分（仅数据源 `baseScore`，向量不一致不采用）、等级、引用与时间；面板 / JSON / Markdown / CycloneDX `ratings.score` / CLI `--vuln-nvd` 同步；`vulnerability_test.dart` +5 等 10 条新测试 |
| 第 5 节 #10 官方基线仅 2 条 / 性能基线 | 🟡 部分解决 | 本地证据包基线已建（`docs/plans/2026-12-18-ai-evidence-baseline.md` + `tool/perf_probe_ai_evidence_test.dart`）；真实模型耗时 / token / 费用与 ΔRSS 基线仍未建；官方基线仍为 2 条 |
| P1-7 Key 未进系统钥匙串 | ✅ 已解决 | `flutter_secure_storage` 10.3.4；`SecureAiCredentialBackend`（macOS 登录钥匙串 / Windows Credential Manager / Linux libsecret），启动读回、写入/清除写穿；钥匙串不可用降级仅内存并在设置页提示；`ai_provider_settings_test.dart` +3、`ai_key_settings_test.dart` +2 |
| 其余交付类条目（P1-2 Windows 闪退、P1-6 真实模型、P2-10 iOS 实机、P2-11 性能基准、P2-12 签名公证） | ❌ / 未验证 | 需实机、真实 Key 或签名证书，本次未变 |

新增能力（审计后）：网络线索去混淆候选（`881a961`）、批量分析同源聚类（`d5e2e2b`）、预置声明式规则模板库（`98f9b62`）、CLI `--ai` 证据包形状修复（`498609b`）、CLI `.ipa` 接入 iOS 安全审计（`IpaAnalysisReader` 移入 `ipa_parser`，GUI/CLI 共用）、漏洞库完整 CVSS 字段与 NVD 富化、Android/iOS 共用「图标目录」组件、加固包 extra 字段解析修复（`archive` 4.7.1）、iOS `ios.assets` 覆盖维度（`Assets.car` 声明 / 存在 / 解析状态）、疑似级发现按规则分组的验证路径（卡片 + Markdown）、iOS 调用关系 N 跳路径查询（`IosCallGraph.findPaths`）、HTML 报告能力概览与本地化（表头 / 正文 / 建议 / 验证路径 / 局限）、HTML 报告统计卡片口径修复与细节本地化（`p0+p1` 高危 / `p2+p3` 待复核、`<html lang>`、覆盖表维度/状态/说明/覆盖量、方法论局限小节、严重度 class 与置信度文案）、批量分析 HTML 导出本地化（标题/表头/状态/聚类说明走 i18n、`<html lang>` 跟随语言包）、证据来源与网络线索类型 / 解码方式本地化（`evidenceSourceLabel` / `networkClueTypeLabel` / `networkDecodeEncodingLabel`，界面 + Markdown + HTML，JSON 保留枚举名）、Markdown 报告档位 / 置信度 / 敏感信息类型本地化（`SecurityLabelText` 统一五处呈现；盗 U 等级走本地化文案；敏感信息表格列标题走 i18n）、报告与历史页残留机器名 / 英文收尾（HTML 头部平台与标题回退、Markdown iOS 图标配置摘要、盗 U 链 `rules` 与基线 `expected` / `actual` 标签、历史页运行状态走 `history.status_*`）、加固包范围横幅（检测到 `ANDROID-PACKER` 时安全页横幅 / Markdown 引用块 / HTML `.callout` 三处共用 `AnalysisReport.hardeningBanner`，`{names}` 带壳名；只看 `ANDROID-PACKER`，不看弱加固线索）、跨主题能力聚合（`capability_aggregation.dart` 按能力归并规则命中，Markdown / HTML / 安全页总览卡三处共用；组合规则按 `sources` 精确归并，`isMeta` 排除，少于两项能力不渲染；JSON 契约不变）、真实样本发现项全量基线（`test/samples/manifest.json` 的 `expectedFindings` 按 ruleId + severity + confidence 多重集比对，`sample_regression_test.dart` 在 External samples 作业中断言完全一致；本地探针 `tool/sample_baseline_probe_test.dart` 用于更新基线）、CLI `--format html` 与 GUI 报告对齐（`ReportHtml` 改为 GUI 导出报告的英文版：同头部 / 卡片分组 / 发现项列 / 覆盖表 / 局限 / 能力视图 / 网络 / 结构 / 样式，CLI 独有分节追加在后；同一份 GUI 形状报告英文界面下两边输出逐字节一致，`report_html_cli_parity_test.dart`；CLI JSON 补建议 / 局限 / 覆盖说明）、HTML 报告交互增强（目录锚点 / `<details>` 折叠小节 / 严重度筛选，原生 HTML+CSS 无脚本无外链，GUI 与 CLI 同步；打印时隐藏目录与筛选条；`html_report.filter_all` 六语言）、解析诊断严重度本地化（`AnalysisDiagnosticText.severity`，Markdown 表格与复制文本走 `report.diagnostic_severity_*`，稳定 code 与 JSON 枚举名保留；六语言新增 3 键）、CLI 报告形状修复与 Markdown 补齐（`secrets` 摘要规整为 v16 命中数组、HTML 兼容 `vulnerabilities.hits` / `secrets.matches`、Markdown 补建议 / 局限 / 覆盖说明 / 漏洞 / 敏感信息小节）、CLI `libraries` 形状对齐（`identifiedSdks` → `identifiedSdkCount`、组条目补 `hits` 去 `count`，带规则的 CLI 报告通过 v16 校验）、CLI 形状对照加固（`cliExtraPaths` 补 `findings[].fingerprint`；形状对照加真实夹具带规则回归）、CLI AAB（`security: null`）报告修复（`findings: []` / `coverage.hasGaps: true` / `report.security_not_analyzed` 局限，Markdown 不把「没查」写成「没有」）、CLI 原始输出契约校验（`cli_output_schema_test.dart` 按 `appinfotool-cli-v1.schema.json` 校验真实输出；契约补 `packages` / `secrets` / `vulnerabilities` / `callGraph` 字段）、真实样本覆盖维度全量基线（`expectedCoverage`：每样本 18 个维度的 `id / status / covered / limit` 全量快照，按 id 对齐比较）、SARIF 级别修复与信息增强（p0/p1 → error、p2 → warning、p3/info/unknown → note；`informationUri` 改为当前仓库；规则 `help` / `defaultConfiguration` / `tags`；结果 `partialFingerprints` 与建议 / 局限 / 编码 / 证据来源）、差异报告 HTML 导出（`DiffReport.renderHtml` 自包含单文件，与单包报告共用样式表与目录 / 折叠交互，内容与 Markdown 同源；`ExportDiffDialog` 新增 HTML 格式）、公开 iOS 真实样本接入（`test/samples/manifest.json` 新增 iSH 1.3.2，9 条发现项 + 12 个覆盖维度全量基线，CI 自动覆盖 `android,ios`；修复样本脚本丢失 `IpaSecurityReady`、真实 IPA 界面测试过时断言；`IosSignaturePanel` 补回验证失败的提示与原始输出；安全语料基线支持公开样本子集）。

最新回归（2027-01-02，公开 iOS 样本接入后）：根 `flutter test` 2,332 passed / 25 skipped；
9 个子包 1043 passed / 3 skipped；合计 3,375 passed / 28 skipped；`dart format` 742 文件 0 changed；
`flutter analyze` 0 issue；6 个语言包各 2,384 键。

结论不变：**3.1.0 正式版 NO-GO**，阻塞项与第 1 节一致。
