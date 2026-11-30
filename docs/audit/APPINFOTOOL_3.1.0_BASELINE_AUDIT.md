# AppInfoTool 3.1.0 基线审计

- 审计日期：2026-11-30
- 审计范围：仓库当前 `main`，只读；未修改任何业务代码
- 结论：**CONDITIONAL GO**（Stage 1 可立即开始；AI 相关阶段需先做两项依赖/隐私决策，见 §10）

## 1. 审计方法与基线

执行过的只读命令与结果：

| 命令 | 结果 |
| --- | --- |
| `git branch --show-current` | `main` |
| `git log --oneline -3` | `bb90766 feat(cli): HTML…` / `2d35148 feat(cli): --format html` / `2b5945a feat(skills)` |
| `git status --short` | 干净 |
| `git tag --sort=-creatordate \| head` | `v3.0.0-rc.4`、`v3.0.0-rc.3`、`v3.0.0-rc.2`、`v3.0.0-rc.1`、`v2.11.0` |
| `grep '^version:' pubspec.yaml` | `3.0.0-rc.4`（**不是** 3.1.0；候选版，未转正） |
| `find lib -name '*.dart'` | 180 文件 / 97,739 行 |
| `find packages -name '*.dart'` | 236 文件 / 64,243 行（不含 build） |
| `find … '*_test.dart'` | 311 个测试文件 |
| `dart test`（各包） | analysis_model 209 / apk_parser 326+1skip / ipa_parser 263 / archive_safety 46 / app_analysis 32 |
| 最近一次 CI | run `bb90766` success（Quality / External samples / 三平台构建） |
| `grep -rli "openai\|deepseek\|gemini\|dashscope\|qwen"` | **零命中** |
| `grep -rn "flutter_secure_storage\|keychain"` | **零命中**（只有文案里的“凭据”一词） |
| `grep -n "^  http:\|dio:" pubspec.yaml` | **没有 HTTP 客户端依赖** |

版本事实：当前是 3.0.0 候选版第 4 个，`v3.0.0` 正式 tag 尚不存在；验收文档 `docs/audit/APPINFOTOOL_V3_RELEASE_ACCEPTANCE.md` 的判定仍是 NO-GO（缺 Windows/Linux 实机与 iOS 端到端）。

## 2. 现有架构（实测）

```text
lib/                      Flutter 桌面 UI（Riverpod）
├── apkparser/            APK/XAPK/APKM/APKS/AAB 装配层（调用 packages/apk_parser）
├── ipaparser/            IPA 装配层（调用 packages/ipa_parser）
├── models/analysis/      PackageAnalysisResult / AnalysisRun / PackageDiff 适配
├── providers/            解析任务、状态、历史
├── ui/                   Shell / Overview / Diff
├── pages/                InfoPage（详情 12 个 Tab）、Settings、Install
├── widgets/              各 Tab 面板（权限、库、签名、SBOM、调用图…）
├── utils/                安全审计、报告、导出、CLI 之外的引擎胶水
└── gen/                  slang 生成的六语言文案

packages/
├── analysis_model/       安全 Finding/Evidence/Artifact/LoadGraph/Coverage/Secret/处置/SBOM 模型 + 报告契约
├── apk_parser/           纯 Dart：AXML、ARSC、DEX、ELF、签名 v1-v3.1、LibChecker、AAB
├── ipa_parser/           纯 Dart：Mach-O、CodeSign、X.509、IPA 容器、调用图
├── archive_safety/       文件树、ZIP 预算、路径穿越防护
└── app_analysis/         无头流水线 + CLI（json/report/sarif/markdown/html/cyclonedx/spdx）
```

关键事实：**解析与判定全部本地**。除「设置里显式下载 aapt2/apksigner」外没有网络出口；没有大模型调用，也没有运行时提示词。

## 3. 已具备能力（带证据）

| 能力 | 证据 |
| --- | --- |
| APK 全量解析（清单/ARSC/DEX/ELF/签名） | `packages/apk_parser/lib/src/{binary_xml,arsc_parser,dex/*,native/elf,apk_signing_block}.dart` |
| AAB 解析（清单、资源、权限、组件、compileSdk） | `packages/apk_parser/lib/src/aab/aab_reader.dart`、`lib/apkparser/apk_info.dart:_getAabInfo` |
| IPA 解析（Mach-O/签名/描述文件/嵌套框架） | `packages/ipa_parser/lib/src/{macho,ipa_analysis,x509}.dart` |
| 安全规则引擎（Android 47 / iOS 44 个规则 id） | `packages/apk_parser/lib/src/security/`、`packages/ipa_parser/lib/src/security/` |
| Finding/Evidence/Artifact/LoadGraph/Coverage 模型 | `packages/analysis_model/lib/src/security_finding.dart`（`SecurityEvidence.id` 与 `evidenceId` 派生）、`load_graph.dart`、`artifact_inventory.dart`、`analysis_coverage.dart` |
| 证据稳定 ID | `SecurityEvidence.id`（可空）+ `_deriveEvidenceId()`（source/location/redacted/detail 的 SHA-256 截断） |
| 敏感信息扫描 + 脱敏 | `packages/analysis_model/lib/src/v3/secret_{match,scanner}.dart`（8 类，只给脱敏值与 sha256） |
| 库/SDK 识别与 SBOM | `lib/utils/{component_catalog,ios_component_catalog,sbom_builder}.dart`、`analysis_model/v3/sbom.dart` |
| 双包字段与集合差异（Android + iOS） | `packages/analysis_model/lib/src/package_diff.dart`、`lib/models/analysis/package_diff_adapter.dart`（iOS 已含 entitlements/URL scheme/原生符号差异） |
| 报告（v16，Markdown/JSON/HTML） | `lib/utils/analysis_report.dart`、`docs/contracts/analysis-report-v16.schema.json`、CLI `report_html.dart` |
| CLI（7 种输出，含 SARIF） | `packages/app_analysis/bin/appinfotool_cli.dart` |
| 离线漏洞匹配（Maven/npm/PyPI） | `packages/analysis_model/lib/src/v3/vulnerability_matching.dart`、CLI `--vuln` |
| 内置 Skills（6 个） | `.claude/skills/`、`tool/skills/{validate_skills,skill_policy,test_skills}.py` |
| 验收脚本 | `tool/acceptance/run_acceptance.py`（A1–A5 + 人工项） |

## 4. 缺失与半成品

| 缺口 | 现状证据 |
| --- | --- |
| AI Provider 抽象与四家适配 | 全仓库无 openai/deepseek/gemini/qwen 字符串，无 HTTP 依赖 |
| API Key 安全存储 | 无 flutter_secure_storage / keychain 调用；现有 `shared_preferences` 是明文 |
| Evidence Package（打包/哈希/预算/分批） | 只有散落的 `ReportExtras.collect`，无统一 AIEvidencePackage 与 `evidence_package_hash` |
| AI 输出本地校验器 | 不存在；现有 `schema_validation.dart` 只校验报告契约 |
| AI 任务模型与持久化 | 只有 `AnalysisRun`（本地解析历史），无 `AIAnalysisTask`/`AIUsageRecord` |
| AI 双包差异解释与变化分类 | `PackageDiff` 有字段/集合差异，但没有 SIGNATURE_CHANGED/PACKING_CHANGED 等分类，也不含 iOS 签名规范化 |
| iOS 签名规范化对比 | 未实现：没有 CodeDirectory 区间规范化，只有证书/描述文件字段差异 |
| 运行时 System Prompt 与 Prompt Injection 防护 | 无运行时 AI，自然也没有对应策略文件 |
| 第 7 个 Skill（orchestrator）与 `.agents/skills` 镜像 | 现有 6 个 Skill + `_shared`，目录是 `.claude/skills`；无 orchestrator、无 `references/` 拆分、无同步脚本 |
| CLI `ai analyze/compare/evidence` | 现有 CLI 只有单包分析，无子命令框架 |
| AI UI（设置/入口/任务/结果/历史） | 无 |

## 5. 不应重复开发的模块

- 解析：`packages/apk_parser`、`packages/ipa_parser`（含 AAB/Mach-O/签名）——AI 阶段只读这些模型。
- 规则：`security_finding.dart` 的枚举与既有规则；AI 只能引用 Finding，不新增平行分类。
- 证据：`SecurityEvidence`、`LoadGraph`、`ArtifactInventory`、`AnalysisCoverage`、`SecretMatch`。
- 报告：`ReportSchema` + `analysis_report.dart` + `report_html.dart`（AI 结果应作为新分节扩展，而不是第二套报告器）。
- 脱敏：`SecretScanner` 的既有策略；AI 发送前复用同一套 redaction。

## 6. 需要扩展的模型（不新建平行体系）

1. `SecurityEvidence`：`id` 已存在，建议在生成侧强制非空（当前可空 + 派生），保证 AI 引用可校验。
2. `AnalysisCoverage`：已能表达 covered/partial/missing/failed；AI 阶段只需把「未发送」的原因补进 limitations。
3. `PackageDiff`：扩展变化分类与「签名/加固/代码」判定原因字段，不替换现有字段。
4. `ReportSchema`：v17 增加 `aiAnalysis` 分节（provider/model/promptVersion/evidenceHash/tokenUsage/findings），保持 v16 字段不变。
5. `AnalysisRun`：增加 `aiTaskId` 关联，避免再造一套历史。

## 7. 需求矩阵（说明书 → 现状）

图例：EXISTING 已有 / EXTEND 扩展 / NEW 新增 / BLOCKED 阻塞 / NOT_APPLICABLE 不适用

| 说明书要求 | 判定 | 落点 |
| --- | --- | --- |
| 解析 APK/IPA 并产出事实 | EXISTING | `packages/*`, `lib/apkparser`, `lib/ipaparser` |
| 规则引擎与 Finding | EXISTING | `security/` 规则 + `SecurityFinding` |
| Evidence/Artifact/LoadGraph/Coverage | EXISTING | `analysis_model`（ID 派生已具备，需强制化 = EXTEND） |
| 敏感信息脱敏 | EXISTING | `SecretScanner`（AI 发送前复用） |
| 报告 Markdown/JSON/HTML | EXISTING | schema v16；AI 分节 = EXTEND |
| CLI 单包分析 | EXISTING | `appinfotool_cli` |
| Skills 基础工具链 | EXISTING | 6 Skill + validator/tests（第 7 个 = EXTEND） |
| 7 个 Skill + references + `.agents` 镜像 + 同步脚本 | EXTEND | 需新增 orchestrator、references、`sync_skills.py` |
| 证据包 Evidence Package | NEW | 新 `lib/features/ai_security/evidence/`（依赖现有模型） |
| AI Provider 抽象 + 4 家 + Compatible | NEW | 需新增 HTTP 依赖或 `dart:io HttpClient` 封装；ADR 见 §10 |
| API Key 安全存储 | NEW | 需 `flutter_secure_storage`（或平台通道）；当前无 |
| 请求超时/取消/重试/429/5xx/无效 JSON | NEW | Provider 层 |
| Token 预算/用量/成本 | NEW | 证据打包 + usage 记录；成本只在有价格表时计算 |
| 单应用 AI 分析与六大风险 | NEW | 复用 Finding/Evidence，只新增研判与校验 |
| 本地结果校验（证据 ID/严重度/置信度/Coverage） | NEW | `validator/`；可复用 `schema_validation.dart` 思路 |
| Prompt Injection 防护 | NEW | 运行时 prompt 策略文档 + 输入用数据边界包裹 |
| Android 原包 vs 加固对比 | EXTEND | `PackageDiff` + 分类器 + AI 解释 |
| iOS 原包 vs 重签名对比 | EXTEND | 需补签名规范化（BLOCKED 部分：无真实重签名样本） |
| UI：AI 设置/入口/任务/结果/历史 | NEW | 遵循现有 V4 设计系统 |
| CLI `ai analyze/compare/evidence` | EXTEND | 现有 CLI 加子命令，保持退出码兼容 |
| 运行时 Prompt 与 Skills 分离 | NEW | `docs/ai-security/RUNTIME_PROMPT_POLICY.md` |
| 真实样本库与负向测试 | NEW | 需自建最小样本；不得提交未授权商业包 |
| 平台实机验收（Win/Linux/iOS） | BLOCKED | 本机无 Windows/Linux/iOS 设备；仓库脚本已就绪（`tool/acceptance`） |

## 8. 风险与技术债

1. **隐私边界变化（最高）**：应用目前只有「显式下载工具」一个出口。引入 AI 后会把结构化证据发到第三方，必须默认关闭、发送前预览、可取消，并在 README 与设置里写明「发什么、发给谁」。
2. **凭据存储**：`shared_preferences` 是明文。API Key 必须进系统钥匙串；否则一次误导出就是泄露。
3. **双套报告组装**：GUI 与 CLI 各一套（`analysis_report.dart` / `report_v14.dart`），AI 分节若两边都改，容易再次漂移；建议先在 `analysis_model` 定义 AI 分节 schema，再由两端映射。
4. **测试样本**：AI 场景需要「相册/OCR/上传/钱包/敏感信息/动态加载」样本；合成样本必须标注，不得冒充真实应用。
5. **iOS Diff 依据**：没有重签名样本，签名规范化只能先用合成 Mach-O 单测证明，不能宣称已支持真实重签名检测。
6. **历史遗留**：20 个真实样本测试在 CI 中 skip（仅有两份公开 APK）；Windows/Linux 无实机验收；这些不阻塞 3.1.0 开发，但会影响最终 GO。
7. **新增依赖**：HTTP 与安全存储插件会改变构建矩阵（Windows 需 Credential Manager 后端），需在 Stage 2 前做依赖 ADR。

## 9. 变更范围与阶段建议

预计新增代码集中在新目录，不改解析器：

```text
lib/features/ai_security/{domain,data,evidence,analysis,diff,reports,presentation}/
packages/analysis_model/lib/src/v3/ai_*.dart     # 契约（不依赖 Flutter）
packages/app_analysis/lib/src/ai_*.dart          # 无头执行与 CLI
docs/ai-security/                                 # 分类/证据/置信度/隐私/prompt 策略
.agents/skills/ + .claude/skills/（镜像）          # 7 个 Skill
tool/skills/sync_skills.py                        # 镜像同步与 --check
```

阶段准入建议：

| Stage | 准入 | 主要风险 |
| --- | --- | --- |
| 0 基线审计 | **GO**（本文件） | 无 |
| 1 Skills（7 个 + 镜像同步） | **GO** | 与运行时 prompt 混淆，需文档边界 |
| 2 Provider | CONDITIONAL | 需先定 §10 两项决策；无 key 时只能用 mock |
| 3 Evidence Engine | GO | 预算与脱敏需与既有 SecretScanner 对齐 |
| 4 单应用 AI 分析 | CONDITIONAL | 依赖 Stage 2/3；负向测试需样本 |
| 5/6 双包 diff | CONDITIONAL | iOS 无重签名样本；分类需证据 |
| 7 UI | GO（设计系统已成熟） | 不得另起风格 |
| 8 CLI/国际化/回归 | GO | 保持旧命令与退出码 |
| 9 发布验收 | NO-GO（当前） | Windows/Linux 实机、iOS 真机 |

## 10. 需要决策的阻塞项（Stage 2 前）

1. **HTTP 实现**：加 `http`/`dio` 依赖，还是用 `dart:io HttpClient` 自封装？前者生态好、后者零新依赖但需自己处理重试/流式/取消。建议：Stage 2 先做 `HttpClient` 薄封装 + 可注入 Transport，避免为四家 SDK 引入四套依赖。
2. **安全存储**：`flutter_secure_storage`（macOS Keychain / Windows Credential Manager / Linux libsecret）会新增平台插件；若不允许新插件，则必须实现「不持久化 Key、每次会话输入」的降级方案。需要明确选哪条。
3. **默认发送范围**：结构化证据默认发送，还是每次弹预览强制确认？建议默认「预览 + 确认」，可在设置里改为记住选择。
4. **样本授权**：AI 负向测试是否允许提交自建合成 APK/IPA（标注 synthetic）？建议允许，商业样本一律不入库。

## 11. 判定

- 基线可追溯：是（commit `bb90766`，工作区干净，版本 3.0.0-rc.4）。
- 解析/证据/报告/CLI/Skills 基础：**已具备**，AI 阶段应复用而非重写。
- AI 能力：**完全缺失**（provider、证据包、校验器、任务、UI、CLI 子命令）。
- Stage 1 无阻塞，可立即执行；Stage 2 起依赖 §10 的两项决策。

**结论：CONDITIONAL GO。** 建议先建 `feature/3.1.0-ai-security` 分支，按 Stage 1 → 2 → … 逐阶段推进，每阶段单独验收报告。
