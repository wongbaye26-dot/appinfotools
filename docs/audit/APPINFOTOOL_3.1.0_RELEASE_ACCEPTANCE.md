# AppInfoTool 3.1.0 发布验收

> 最新复核：**2027-01-02（`main @ 2342bce`，`v3.1.0-rc.22` 之后 main）** —— 结论仍为 **NO-GO**，见下方「最新复核」。2026-12-06（rc.2）的原始记录保留在分隔线之后作为历史快照。

## 最新复核：2027-01-02（rc.22 之后 main）

日期：2027-01-02 · 分支 `main` · 基线 `main @ 2342bce` · 候选版本 `3.1.0-rc.22`（tag 指向 `3a3aac3`，其后 main 有新提交）

### 结论

**NO-GO（不可作为 3.1.0 正式版发布）。** 自 rc.2 以来，AI 历史持久化、AI HTML 报告、主报告 MD / HTML AI 附录、批量分析、CLI 门禁均已完成并有测试；rc.17 之后又补齐了许可证清单（F05 数据源）、类级调用图 N 跳路径、批量同源聚类、网络线索去混淆候选、预置规则模板库、离线漏洞库版本化与回滚，并把 README / 进度表 / 验收记录 / known-issues 对齐到 rc.17。rc.21 之后（2026-12-29）又补齐：跨主题能力聚合（`capability_aggregation.dart`，Markdown / HTML / 安全页共用）、真实样本「期望结论」全量基线（`test/samples/manifest.json` 的 `expectedFindings`，External samples 作业断言完全一致）、CLI `--format html` 与 GUI 导出对齐（同章节 / 同口径 / 同交互，英文界面逐字节一致）及 HTML 交互增强（目录锚点 / `<details>` 折叠 / 严重度筛选，原生 HTML+CSS 无脚本无外链）、解析诊断严重度本地化、CLI 报告形状修复（`secrets` 规整为 v16 命中数组、`libraries` 映射为 `identifiedSdkCount` + `hits`、HTML 兼容 `vulnerabilities.hits` / `secrets.matches`）与 Markdown 补齐（建议 / 局限 / 覆盖说明 / 漏洞 / 敏感信息）、形状对照加真实夹具（带规则）回归、CLI AAB（`security: null`）报告修复（不把「没查」写成「没有」）、真实样本覆盖维度全量基线（`expectedCoverage`）、SARIF 级别修复与信息增强（严重度枚举映射、`informationUri` 改为当前仓库、`help` / `partialFingerprints` / 建议局限与证据来源）、差异报告 HTML 导出（`DiffReport.renderHtml`，自包含单文件、与单包报告共用样式与折叠交互；`ExportDiffDialog` 新增 HTML）、公开 iOS 真实样本接入（`test/samples/manifest.json` 新增 iSH 1.3.2，iOS 侧首次进入 CI 真实样本门禁；修复样本脚本两阶段安全审计收集、真实 IPA 界面测试过时断言、签名面板失败诊断与原始输出）。但仍有两项阻塞未验证：真实模型端到端、三平台实机验收（Windows 最大化闪退 rc.16 UIA 屏蔽未实机确认）。API Key 已改存系统钥匙串（`flutter_secure_storage`，不可用时降级仅本次运行）。完整评分（功能 93 / 质量 95 / 交付 55）见 `APPINFOTOOL_3.1.0_COMPLETENESS_AUDIT_2026-12-17.md`。

### 自 rc.2 已解决

| rc.2 时的问题 | 当前状态 | 证据 |
|---|---|---|
| AI 结果无历史 | ✅ | `ai_run_store.dart`（`ai_runs/` 最多 50 条，先写 tmp 再 rename）、`ai_history_dialog.dart` |
| AI 报告缺 HTML | ✅ | `html_report.dart` 接入 AI 研判 |
| 主报告不含 AI 段落 | ✅（MD / HTML） | `AnalysisReport.render(aiAppendix:)`；JSON 故意不混入，AI 走独立 `ai-report-1` 契约 |
| 批量分析 / CLI 门禁 | ✅ 新增 | `batch_page.dart` / `batch_analysis.dart`、`gate_cli.dart`；`--fail-on` / `--baseline`，退出码 1 / 2 / 3 实测生效 |
| 许可证差异缺数据源（P2-9） | ✅ | `b045a6d`；Maven `pom.xml` / npm `package.json` / PyPI `METADATA` 声明进组件与 SBOM / 报告 / 差异 |
| 调用图只有 1 跳 | ✅ | `be276c2`；`DexCallGraph.findPaths` 1–6 跳路径查询 |
| 批量分析无同源聚类 | ✅ | `d5e2e2b`；同签名证书 / 同包名并查集分组，导出带组号 |
| 网络线索只有字面值 | ✅ | `881a961`；单层 base64 / base64url / hex / 反转解码候选，与字面线索分列 |
| 自定义规则无预置模板 | ✅ | `98f9b62`；8 条声明式模板 + 设置页「规则模板」入口 |
| 漏洞库只有导入 / 清除 / 读取 | ✅ | `1ea88c1`；版本快照 + 历史版本回滚（最多保留 5 版）；本轮补齐 OSV 完整 CVSS 字段（多版本取最高、`references` / 时间）与 NVD JSON 2.0 / 1.1 富化（单独 `nvd.json`，不参与坐标匹配；面板 / 报告 / SBOM / CLI `--vuln-nvd`） |
| CLI `--ai` 取证为空 / IPA 无安全审计 | ✅ | `498609b` 兼容无头输出形状；本轮 `IpaAnalysisReader` 移入 `ipa_parser`，CLI `.ipa` 接入 iOS 安全审计（`sun_signed.ipa` 17 条发现、`wnsr_signed.ipa` 16 条） |
| 文档版本漂移（P2-8） | ✅ | `25ce0d1` 对齐 README / 进度表 / 验收记录 / known-issues 到 rc.17；本次复核更新测试计数与新增能力 |
| API Key 只存内存（P1-7） | ✅ | `flutter_secure_storage` 10.3.4 + `SecureAiCredentialBackend`（macOS 登录钥匙串 / Windows Credential Manager / Linux libsecret）；启动读回 + 写穿 + 不可用降级提示；测试 +5 |

### 回归数字（2027-01-02，`main @ 2342bce`）

```
flutter analyze                          No issues found
dart format --set-exit-if-changed        0 changed / 742 files
flutter test                             2332 passed / 25 skipped
analysis_model                           235
apk_parser                               339 passed / 2 skipped
ipa_parser                               271
archive_safety                           47
app_analysis                             77
ai_provider                              11
ai_evidence                              14
ai_analysis                              25
app_icon_extractor                       24 passed / 1 skipped
```

合计 3375 passed / 28 skipped（子包 1043 passed / 3 skipped）；6 个语言包各 2,384 键。

### 仍未解决

- 真实模型端到端未验证（无真实 Key 成功 / 失败 / 拒绝样本留档）。
- Windows / Linux / iOS 真机验收清单未执行；Windows 最大化闪退 rc.16 实验性屏蔽 UIA 未实机确认。
- macOS ad-hoc / Windows 未签名；macOS 未公证。
- 真实加固成对样本 / 真实重签 IPA 未验证。
- 官方基线库仅 2 条；AI 性能 / 成本基准与 ΔRSS 回归基线未建立。
- 本地 `dist/` 产物滞后；`v3.1.0-rc.18` 的 CI 标签运行 #413 成功，GitHub Release 已创建（Pre-release，5 个资产）；`v3.1.0-rc.19` 的 CI 标签运行 #417 成功，GitHub Release 已创建（Pre-release，5 个资产）；`v3.1.0-rc.20` 的 CI 标签运行 #429 成功，GitHub Release 已创建（Pre-release，5 个资产）；`v3.1.0-rc.21` 的 CI 标签运行 #444 成功，GitHub Release 已创建（Pre-release，5 个资产：Windows Setup.exe / Windows zip / Windows thumbnail-selftest zip / macOS-universal.dmg / Linux AppImage），其后的提交尚未打新 tag；`v3.1.0-rc.22` 的 CI 标签运行 #464 成功，GitHub Release 已创建（Pre-release，5 个资产：Linux AppImage 13.6 MB / macOS-universal.dmg 37.6 MB / Windows Setup.exe 16.5 MB / Windows thumbnail-selftest zip 3.3 MB / Windows zip 19.1 MB）。
- rc.21 之后的 main 推送中，Quality / External samples / build-windows / build-linux 全部成功；`build-macos` 曾因 `macos-latest`（arm64 池）排队约 15 分钟后被 GitHub 取消（0 步，非代码问题，2026-12-29 晚累计 7 次、12-30 白天 1 次）。2026-12-30 已把 `build-macos` 改用 `macos-15-intel`（Intel 池独立容量、内存更大，Flutter release 仍产出 universal 包），run `52707741703` 五个作业全部 success（`build-macos` 14 步：DMG 校验 + 启动冒烟通过）；rc.22 标签运行 #464（run `52747763400`）五个作业 + `create-release` 全部 success，同提交的 main 运行 #463（run `52747763363`）五个作业同样全 success。

### 转正式 GO 的最小动作

1. 用真实 Key 对一份真实 APK 跑一次端到端，把模型返回与校验结果留档。
2. Windows 11 实机确认 rc.16 UIA 屏蔽是否解决最大化闪退；若仍崩，回退实验并更新 known-issues。
3. Windows / Linux / iOS 真机按 `APPINFOTOOL_2.11.1_MANUAL_ACCEPTANCE.md` 走一遍并回填。
4. 在此之前保持 prerelease（当前最新正式 Release 仍为 v2.11.0）。

---

以下为 2026-12-06（rc.2）原始记录，保留作为历史快照。

日期：2026-12-06（rc.2 复核） · 分支 `feature/3.1.0-ai-security` · 基线 `main @ bb90766` · 候选版本 `3.1.0-rc.2`

## 结论

**CONDITIONAL GO（有条件发布候选版）。** 引擎、证据、编排、UI、CLI 与回归均可复现；**真实模型端到端、真实加固/重签成对样本、Windows/Linux 实机**三项未验证，因此不宣称「正式版就绪」。

## 阶段结论

| Stage | 内容 | 结论 |
|---|---|---|
| 0 | 基线审计 | PASS（`docs/audit/APPINFOTOOL_3.1.0_BASELINE_AUDIT.md`） |
| 1 | 7 个 Skill + 统一规范 + 镜像同步 | PASS（CI 校验 S01–S10） |
| 2 | Provider 层 | PASS / PARTIAL（A06：Key 未入系统钥匙串） |
| 3 | 证据包与引用校验 | PASS |
| 4 | 单包研判 | PASS |
| 5 | 双包对比 | PASS（限制：无真实加固成对样本） |
| 6 | iOS 重签名对比 | PASS（合成 diff；无真实重签样本） |
| 7 | 设置 / 任务 / 结果 UI | PASS / PARTIAL（无历史持久化） |
| 8 | CLI 与导出 | PASS（主报告未含 AI 段落） |

## A01–A24 判定

| # | 项目 | 判定 | 证据 |
|---|---|---|---|
| A01 | 基线审计 | PASS | Stage 0 报告，`main @ bb90766` |
| A02 | 7 个 Skill 结构 | PASS | `validator` S01/S02 全通过 |
| A03 | Agent 实际发现并调用 Skill | UNVERIFIED | 本会话运行环境不自动加载项目 Skills，无法证明「被发现」 |
| A04 | `.claude` 镜像一致 | PASS | `sync_skills.py --check`，CI 步骤 |
| A05 | Provider mock 流程 | PASS | `provider_test.dart` 11 条，本机 HttpServer |
| A06 | Key 安全 | PARTIAL | 只存内存、不落盘、不进报告；未接系统钥匙串 |
| A07 | 证据包 | PASS | `ai_evidence` 13 条；预算、去重、分批 |
| A08 | 引用校验器 | PASS | 不存在 / 未发送 / 跨批次 / 跨样本 / 工件缺失均拒绝 |
| A09 | 脱敏 | PASS | 密钥只出脱敏值 + 哈希；HTTP 日志脱敏 |
| A10 | Coverage 语义 | PASS | failed/notScanned → 不可分析；partial 降级 |
| A11 | 单包 AI 分析 | PASS | 真实 APK → 断言契约零违规 |
| A12 | 六大风险族 | PARTIAL | 六族结构齐全；钱包/相册等样本为合成场景，无真实恶意样本 |
| A13 | 模型输出校验 | PASS | 契约校验 + 禁用定性词 + 严重度/置信度枚举 |
| A14 | 双包对比 | PASS | Android 真实成对；iOS 为合成 diff |
| A15 | UI | PASS | widget 测试 9 条；未做桌面实机点击 |
| A16 | 报告 | PARTIAL | JSON / Markdown 可导出；主报告 schema v16 未含 AI 段落 |
| A17 | CLI | PASS | `--ai` 与既有 7 种格式共存；`app_analysis` 35 条测试 |
| A18 | i18n | PASS | 六语言键一致、占位符、非英文复制白名单 |
| A19 | 性能 | PARTIAL | 无 AI 路径基准；证据包估算 6000 token 上限 |
| A20 | 注入防护 | PASS | 围栏不可闭合、样本文本声明为数据；无真实对抗模型测试 |
| A21 | 回归 | PASS | 根 2,151 passed / 25 skipped；8 个包全绿 |
| A22 | 构建 | PASS | macOS 本地构建；CI windows/macos 绿，linux 为 apt 依赖抖动 |
| A23 | 文档 | PASS | 9 份阶段报告 + README + CHANGELOG |
| A24 | 三平台兼容声明 | UNVERIFIED | 未做 Windows/Linux 实机；不宣称 |

## 回归数字

```
flutter analyze                          No issues found
dart format --set-exit-if-changed        0 changed / 694 files
flutter test                             2151 passed / 25 skipped
analysis_model                           209
apk_parser                               326 passed / 1 skipped
ipa_parser                               263
archive_safety                            46
app_analysis                              35
ai_provider                               11
ai_evidence                               13
ai_analysis                               19
```

## 转正式 GO 的最小动作

1. 用真实 Key 对一份真实 APK 跑一次端到端，把模型返回与校验结果留档。
2. 找一组真实「原包 / 加固包」和一组「原 IPA / 重签 IPA」，跑对比入口。
3. Windows 11 与 Ubuntu 24.04 实机按 `docs/audit/APPINFOTOOL_2.11.1_MANUAL_ACCEPTANCE.md` 走一遍，回填结果。
4. 决定 Key 是否进系统钥匙串（需引入 `flutter_secure_storage` + Linux libsecret）。

## 未解决风险

- 真实模型可能返回契约内但语义错误的结论（当前只能校验形状与引用）。
- 加固样本缺失使「动态加载」族的真实表现未验证。
- AI 结果不持久化，跨会话无法复核同一次结论。
