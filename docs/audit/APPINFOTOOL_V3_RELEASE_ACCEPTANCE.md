# AppInfoTool V3.0 发布验收报告

- 版本基线：`main @ d9e8b3c`（V3 开发周期，领先 `v2.11.0`）
- 报告日期：2026-11-28
- 判定口径：**只有当场可复现的证据才算通过**；本机没有的设备/证书/在线数据一律
  记为「未验证」，不得折算成通过。
- 结论：**NO-GO（不可作为 V3.0 正式发布）**，理由与转 GO 条件见 §10–§11。

## 1. 质量门禁

| 门禁 | 命令 | 结果 |
| --- | --- | --- |
| 格式 | `dart format --set-exit-if-changed lib test packages tool` | 591 文件，0 改动 |
| 静态分析 | `flutter analyze` | No issues found |
| 根测试 | `flutter test` | **2,133 passed / 21 skipped** |
| analysis_model | `dart test`（包内） | 205 passed |
| apk_parser | `dart test`（包内） | 319 passed / 1 skipped |
| ipa_parser | `dart test`（包内） | 263 passed |
| archive_safety | `dart test`（包内） | 46 passed |
| app_analysis（CLI） | `dart test`（包内） | 22 passed |
| app_icon_extractor | `dart test`（包内） | 25 passed |
| i18n | `flutter test test/i18n_coverage_test.dart` | 6 语言 × 1,838 键，逐键一致 |

跳过项均为需要外部真实样本（`APPINFOTOOL_SAMPLES`）的用例，原因在测试输出里逐条打印。

## 2. 功能矩阵（F01–F10）

| 项 | 状态 | 证据 | 明确限制 |
| --- | --- | --- | --- |
| F01 敏感信息 | ✅ | `secret_scanner` + 脱敏/显式查看/报告 v12；`test/secret_scan_panel_test.dart` | 正则启发式；仅文本条目与 DEX 字符串 |
| F02 隐私与 SDK | ✅ | `privacy_inventory` + `PrivacySummaryCard`；`test/privacy_inventory_test.dart` | SDK↔权限关联留给阶段 5 之外，未做因果归因 |
| F03 SBOM | ✅ | CycloneDX 1.5 + SPDX 2.3 导出；`test/sbom_builder_test.dart`、`spdx_builder_test.dart` | 无版本组件不写 version；许可证 NOASSERTION |
| F04 文件浏览器 | ✅ | `PackageBrowserPanel` 树/搜索/文本/图片/Hex + 预览内导出整条；`test/package_browser_panel_test.dart` | 行数上限 400；嵌套归档最多 2 层；导出受会话总预算约束 |
| F05 深度差异 | ✅ | 快照级 `RunComparison` + SBOM 组件差异 + 历史对比 UI；`test/run_comparison_test.dart` | 许可证差异未做（组件只带 name/version） |
| F06 误报处置 | ✅ | `DispositionStore` + 报告 v13 `dispositions`；`test/disposition_store_test.dart` | 无变更流水；按指纹全局生效，不按包隔离 |
| F07 DEX 调用关系 | ✅ | 类级图 + 敏感 API 方法级归属 + 1 跳上游；`test/dex_call_graph_test.dart` | 静态引用 ≠ 运行时路径；方法级只对命中方法 |
| F08 离线漏洞 | ✅ | OSV 本地导入 + Maven（pom.properties）/ npm（package.json）/ PyPI（dist-info、egg-info）坐标匹配 + CVSS 向量展示；`test/vulnerability_scanner_test.dart`、`test/npm_package_reader_test.dart`、`test/pypi_package_reader_test.dart` | 覆盖 Maven / npm / PyPI；**CocoaPods 明确不在范围**（IPA 无 `Podfile.lock`，framework 无 pod 版本字段，硬做就是猜）；不折算 CVSS；不联网；CLI 暂无漏洞匹配 |
| F09 CLI | ✅ | `packages/app_analysis` + APK/XAPK/APKM/AAB/IPA + SARIF 2.1.0 + `--format report`（schema v16，含 `--vuln` 分节）+ `cyclonedx/spdx` + `--secrets` + `--call-graph` | 调用图只输出摘要；`--secrets` 只扫文本条目、有预算 |
| F10 Profile 与规则 | ✅ | Profile 存储 + 图形化规则编辑器 + 扫描器开关；`test/custom_rule_editor_test.dart`、`test/scan_profile_store_test.dart` | 规则只能手写匹配式，无预置模板库 |

## 3. 真实样本证据

公开 APK（可再分发、内容固定）跑 CLI 与 GUI harness：

| 指标 | F-Droid 1.21.1 | FFUpdater 81.0.0 |
| --- | --- | --- |
| 发现数 | 31 | 20 |
| 权限数 | 29 | 16 |
| DEX 类数 | 18,821 | 5,081 |
| 识别 SDK | 45 | 38 |
| 证书 | v2 + v3 各 1 | v2 + v3 各 1 |

调用图（F-Droid，2 DEX）：类 19,378、调用点 413,656、耗时约 0.54 s；
敏感 API 方法级命中 29，上游方法 14。

这些验证了「解析 → 审计 → 库识别 → 签名 → 图」的主链路，但**不覆盖**：XAPK/AAB/IPA
真实样本、超大包、加固样本、Windows/Linux 运行时。

## 4. 阶段结论

| 阶段 | 结论 | 备注 |
| --- | --- | --- |
| 0 基线审计 | PASS | `APPINFOTOOL_V3_BASELINE_AUDIT.md` |
| 1 基础设施 | PASS | Component / Fingerprint / ArtifactIdentity / Evidence / ScanProfile |
| 2 文件浏览器 + 敏感信息 | PASS | 报告 schema v12；安全评审见阶段 2 报告 |
| 3 隐私 + SBOM | PASS | CycloneDX + SPDX + iOS framework 身份 |
| 4 差异 + 误报处置 | PASS（4.2 部分） | SBOM 组件级差异未做 |
| 5 DEX 调用关系 | PASS | 类级图 + 敏感标注 + 上游 |
| 6 离线漏洞 | PARTIAL | 仅本地 OSV + Maven |
| 7 Profile / 自定义规则 | PARTIAL | 无图形化编辑器、无扫描器开关 |
| 8 CLI | PARTIAL | Android 对等；iOS 静态事实已接；报告格式未统一 |
| 9 集成验收 | **本报告** | 判定 NO-GO |

## 5. 未验证项（不得折算为通过）

| 项 | 原因 | 影响 |
| --- | --- | --- |
| Windows 11 实机 | 无 Windows 机器 | 安装包、缩略图处理器、文件关联、adb 流程未实机验证 |
| Ubuntu 24.04 实机 | 无 Linux 机器 | AppImage、Wayland/缩放未验证 |
| iOS 真机安装 | 无 `libimobiledevice`、无设备 | `.ipa` 安装链路只有单测与注入替身 |
| macOS 公证 | 无 Developer ID 证书 | 发布包仍 ad-hoc 签名 |
| 超大/加固样本 | 无样本 | 预算与耗时只在 2 个公开包上量过 |
| 在线漏洞情报 | 设计上不做 | 只有用户导入的本地数据 |

## 6. 已知限制（产品层面）

1. 结论都是静态证据，不执行样本；「没有发现」不等于「安全」。
2. 敏感信息为启发式正则，存在漏报与误报；报告只写脱敏值与指纹。
3. 调用图是静态引用，敏感标注不等于数据实际外发。
4. 版本比较（F08）是启发式，不是完整 semver。
5. CLI 与 GUI 报告格式不同（语义一致，字段名不同）。

## 7. 风险登记

| 风险 | 级别 | 处置 |
| --- | --- | --- |
| 未实机验证就发版 | 高 | 转 GO 前必须完成 §11 的实机项 |
| 加固样本上的假阴性 | 中 | 报告已列覆盖与限制；后续补样本 |
| 敏感信息误报引发的信任问题 | 中 | 默认脱敏 + 「启发式」说明 + 可处置（F06） |
| CLI 被当作权威判定 | 中 | 输出含 `limitations` 与 `coverage`，README 明示不是结论 |
| 规则/情报陈旧 | 中 | 离线更新路径已在设置页提供 |

## 8. 与 2.11.0 的差异（本周期新增）

敏感信息扫描与报告 v12、误报处置与报告 v13、隐私概览、SBOM（CycloneDX/SPDX）、
历史 run 对比、DEX 调用图与敏感标注、离线漏洞、Profile/自定义规则、CLI（Android+iOS 静态事实）。
报告 schema 已到 **v13**，历史快照仍可读（旧快照缺段显示为缺失）。

## 9. 证据索引

- 阶段报告：`docs/reports/v3/phase-{1,2,3,6,8}-report.md`
- 阶段 4/5 证据：提交 `f3f444e`、`fb0d298`、`b704804`、`730178d`、`27107d5`、`a09827b`、`d8811de`
- 契约：`docs/contracts/analysis-report-v13.schema.json`、`docs/contracts/appinfotool-cli-v1.schema.json`
- 基线：`docs/audit/APPINFOTOOL_V3_BASELINE_AUDIT.md`
- 进度表：`docs/product/APPINFOTOOL_V3_PROGRESS.md`

## 10. 发布判定

**NO-GO（V3.0 正式版）**。功能层面十项已有九项可用（八项 ✅、两项 🟡），质量门禁全绿；
但发布验收的三类硬条件未满足：

1. **平台覆盖**：Windows/Linux 完全没有实机验收，iOS 真机安装未跑过。
2. **签名信任**：macOS 仍 ad-hoc，Windows 未签名。
3. **发布流程**：本周期 38 个提交尚未打 tag、未走发布门禁；`v2.11.0` 仍是当前对外版本。

## 11. 转 GO 的最小动作

1. Windows 11 与 Ubuntu 24.04 各跑一遍 `APPINFOTOOL_2.11.1_MANUAL_ACCEPTANCE.md` 清单并回写结果。
2. iOS 真机：装 `libimobiledevice` + 一台设备，跑 `.ipa` 安装并记录 `ideviceinstaller` 输出。
3. macOS：拿到 Developer ID 后签名 + 公证；Windows 至少做代码签名或书面接受风险。
4. 补 1 个 XAPK、1 个 AAB、1 个真实 IPA 进 `test/samples/manifest.json` 的**真实样本**回归矩阵；
   格式矩阵已由 `packages/app_analysis/test/pipeline_formats_test.dart`（真实 ZIP 容器）覆盖，
   缺的是可再分发的外部样本，不是解析路径。
5. 更新本报告为 GO，打 `v3.0.0` tag 并走 `build.yml` 发布门禁。
6. 若只做内测：以上 1–3 可延后，但发布说明必须写明「未实机验证/未签名」。

## 12. 本轮更新（2026-11-28 晚，提交 `07e5dd1`、`1a3083b`、`e206826`、`f1d0570`）

| 变更 | 判定影响 |
| --- | --- |
| F10 图形化规则编辑器 + 扫描器开关（落盘） | F10 🟡 → ✅ |
| F05 SBOM 组件级差异（报告 schema v14） | F05 🟡 → ✅ |
| F09 SARIF 2.1.0 + `docs/ci/` 示例 | 仍 🟡（报告格式未统一），但 CI 可直接消费 |
| F08 CVSS 向量展示（原样，不折算） | 仍 🟡（仅 Maven 生态） |
| F09 CLI 增 `.aab`，格式矩阵测试 | 仍 🟡；格式覆盖已齐 |

指标：根测试 2,091 / 包测试 857 / `flutter analyze` 0 issue / 592 文件格式干净。
判定不变：**NO-GO**，理由仍是平台实机、签名信任、发布流程三项，与功能完成度无关。

## 13. 本轮更新（2026-11-29，`HEAD d9e8b3c`）

| 变更 | 判定影响 |
| --- | --- |
| 报告 schema 走到 **v15**（limitations 统一为 `{code, text}`）| 与 CLI 形状完全一致；破坏性：按字符串读 limitations 的脚本需改读 `.text` |
| SBOM Tab 补识别方式/置信度列、行详情、直接导出 CycloneDX/SPDX | F03 证据增强 |
| iOS 卸载（`-U`）与设备应用列表（`-l`）| 安装模块缺口收窄；真机仍未验证 |
| 混淆资源名 APK 的图标解析修复 | 应用概览准确性 |
| 文件浏览器补「导出条目」（F04）| F04 🟡 → ✅ |
| CLI 补 `cyclonedx` / `spdx` / `--secrets` / `--call-graph` | F09 🟡 → ✅（仅缺全量边表导出）|
| F08 增加 npm 坐标来源（包内 `package.json`）| F08 覆盖从 1 个生态到 2 个；仍 🟡 |
| F08 增加 PyPI 坐标来源（dist-info / egg-info 元数据）| F08 覆盖到 3 个生态；仍 🟡（CocoaPods 缺口） |

复核指标：根测试 **2,133 passed / 21 skipped**；包测试 880（205 + 319 + 263 + 46 + 22 + 25，其中 apk_parser 1 skipped）；
`flutter analyze` 0 issue；`dart format --set-exit-if-changed` 0 改动。

判定不变：**NO-GO**。功能层面 9/10 可用（F04 因缺导出降为 🟡，F09 仍缺 SBOM/敏感信息/调用图），
发布硬条件仍是平台实机、签名信任、发布流程三项。上述 F04/F09 两项已在 §14 关闭。

## 14. 本轮更新（2026-11-29 晚，`HEAD 8819268`）——功能层收口

| 变更 | 判定影响 |
| --- | --- |
| 文件浏览器预览内「导出条目」（整条读取后写盘）| F04 🟡 → ✅ |
| CLI `--call-graph`（类级摘要 + 出度 Top 30 + 敏感 API 命中与 1 跳上游）| F09 🟡 → ✅ |
| F08 扩到 Maven / npm / PyPI 三生态 | F08 🟡 → **✅**（范围见下）|

**F08 范围声明**：只做「包里真实存在结构化元数据」的生态——`META-INF/maven/**.pom.properties`、
包内 `package.json`、`dist-info`/`egg-info` 的 `METADATA`/`PKG-INFO`。CocoaPods 不做：
IPA 不携带 `Podfile.lock`，嵌套 framework 的 Info.plist 也没有 pod 名与版本，任何推断都会
把「看起来像」变成假阳性。CLI 暂不提供漏洞匹配（引擎在应用层，搬动需要新的公共包）。

复核指标：根测试 **2,142 passed / 21 skipped**；`flutter analyze` 0 issue；
`dart format --set-exit-if-changed` 0 改动。

**功能层结论：十项全部 ✅**（F08 按上述范围）。

**发布硬条件复核（仍 NO-GO）**：

| 条件 | 现状 | 证据 |
| --- | --- | --- |
| Windows/Linux 实机 | 未执行 | `docs/audit/APPINFOTOOL_2.11.1_MANUAL_ACCEPTANCE.md` 无回写结果 |
| iOS 真机安装 | 未执行 | 本机无 `idevice_id`/`ideviceinstaller`、无设备 |
| macOS 签名/公证 | 未满足 | `security find-identity -v -p codesigning` = 0 identities |
| Windows 代码签名 | 未满足 | 工作流无 `signtool` 步骤 |
| 真实样本矩阵含 IPA/XAPK/AAB | 部分 | `test/samples/manifest.json` 仅 2 个 APK；XAPK/AAB 由 `pipeline_formats_test.dart` 合成容器覆盖 |
| 版本与 tag | 未发布 | main 未打 `v3.0.0` tag；`v2.11.0` 仍是对外版本 |

转 GO 仍需 §11 的第 1–3 项；功能与质量门禁不再是阻塞项。

## 15. 本轮更新（2026-11-29 深夜）——漏洞匹配下沉与 CLI `--vuln`

| 变更 | 判定影响 |
| --- | --- |
| 匹配策略下沉 `analysis_model`（`matchVulnerabilityCoordinates`）| GUI 与 CLI 共用同一套排序/去重/无版本跳过策略 |
| npm/PyPI 读取下沉 `apk_parser`（`src/content/`）| 读取只有一份实现，GUI 侧保留同名 export 兼容 |
| CLI `--vuln <file>` 输出 `vulnerabilities` 分节 | F08 的 CLI 缺口关闭；不传该参数时整块不出现（不表示「无漏洞」）|

复核指标：根 **2,135 passed / 21 skipped**（7 条 reader 测试迁到 `apk_parser`，故根少 7、包多 7）；
`analysis_model` 207、`apk_parser` 326+1、`app_analysis` 32；`flutter analyze` 0 issue。

新增测试覆盖：匹配策略（严重度排序、未知版本跳过、同漏洞去重、已修复不报）、
CLI 三生态命中与「不传 --vuln 时无键」、reader 在 `apk_parser` 内的 7 条。

## 16. 报告 schema v16（2026-11-29 晚）

| 变更 | 说明 |
| --- | --- |
| 新增顶层 `vulnerabilities` | `{database:{source,loaded,entries}, componentCount, hits[]}`；未执行时整键不出现 |
| CLI `--vuln` 接入 `--format report` | 与 GUI 导出同一形状；契约 `docs/contracts/analysis-report-v16.schema.json` |
| Markdown | 新增「离线漏洞匹配」小节；库未导入或零命中时都写明「不是结论」 |

复核：根 **2,138 passed / 21 skipped**；`analysis_model` 207、`apk_parser` 326+1、`app_analysis` 27；
`flutter analyze` 0 issue；golden 重新生成（v16，未导入库故不含 `vulnerabilities`）。

顺手修掉的问题：
- 契约 v16 最初在**根**写了 `const: 16`（把整个报告约束成数字），校验器报「$: 应为常量 16」；
  正确位置是 `properties.reportSchemaVersion.const`。
- `packages/app_analysis/test/report_alignment_test.dart` 是误放进包里的 GUI 测试（引用 `apk_info_tool`），
  包内无法编译且长期让 `dart test` 变红，已删除（根测试已覆盖同一断言）。

## 17. 候选版 3.0.0-rc.1（2026-11-29）

- `pubspec.yaml` `2.11.0` → **`3.0.0-rc.1`**；tag `v3.0.0-rc.1` 指向候选版提交。
- 候选范围：V3 功能层十项 + 报告 schema v16 + SBOM 带漏洞 + CLI 六种输出格式。
- **仍是 NO-GO 转 GO 的条件**：§11 第 1–3 项（真实 iOS 样本进 CI、Windows 11 与
  Ubuntu 24.04 实机验收、重跑全量确认 skip 只剩无法执行项）。
- 打 tag 会触发真实样本门禁：CI 从 `test/samples/manifest.json` 拉两份公开 APK
  （F-Droid 1.21.1、FFUpdater 81.0.0），iOS 无样本时发布正文自动带「iOS 未覆盖」警告。

### 17.1 rc.1 发布记录（2026-11-29）

- tag `v3.0.0-rc.1` → `caa0a96`；Release 标记为 prerelease，5 个产物：
  Linux AppImage 13.6 MB、macOS DMG 37.9 MB、Windows Setup 16.7 MB、
  Windows ZIP 19.2 MB、Windows 缩略图自检包 3.2 MB。
- CI：Quality、External samples、三平台构建、create-release 全绿
  （运行 `46255150219`）。
- 真实样本门禁只覆盖 Android（公开样本是两份 F-Droid APK）。
  **rc.1 的发布正文没有写明这一点**（当时只在 annotations 里警告）；
  已在工作流中补上「无 .ipa 时正文前置说明」，下一个 tag 生效。
- 期间修掉两个真实缺陷：CI format 风格随包 language version 漂移
  （格式化前逐包 `dart pub get`）；`SecurityFindingsPanel` 的严重度 chip
  缺 Material 祖先会让整页后续卡片消失。

## 18. 3.0.0-rc.2（候选版 2）

`v3.0.0-rc.2` 相对 rc.1 的差异仅为工程质量修复，不新增分析能力：

| 项 | 内容 |
| --- | --- |
| CI | Check formatting 前逐包 `dart pub get`，消除语言版本导致的误报 |
| 崩溃 | 安全发现严重度 chip 补 Material 祖先，真实样本下整页卡片不再消失 |
| 验收 | 新增 `tool/acceptance/`，自动项 + 人工确认 + 报告，16 条自测进 CI |
| 发布说明 | 无 `.ipa` 时正文自动声明门禁只覆盖 Android |

**判定：仍是候选版（prerelease）。** §11 的三项外部条件未满足前不打正式版：
Windows/Linux 实机验收记录、iOS 真机安装验证、真实 `.ipa` 进入 CI 门禁。

## 19. 3.0.0-rc.3（候选版 3）

仅修发布说明的覆盖范围声明：rc.1/rc.2 的正文里没有「门禁只覆盖 Android」，
因为警告段读的 `APPINFOTOOL_SAMPLES` 在 create-release job 里为空。现在由
external-samples 的 step output 传递实际平台，发布正文按 `android`、`android,ios`、
`none` 三种情况分别声明。分析能力与 rc.2 相同，判定仍为**候选版**。

## 20. 3.0.0-rc.4（候选版 4）

- 概览页重命名入口回到页头，覆盖 IPA（`apkInfo` 为空）与窄窗口两种此前缺失的情形；
  新增两条 widget 测试（窄窗口 + IPA、宽松版式双入口）。
- 页头动作区 `Wrap` 包 `Flexible`，修 1280 宽窗口的 17px 溢出。
- README 中英文按当前能力重写，结构一致性校验（标题层级 / 代码块数 / 链接集合）通过。
- 测试：根 2,140 passed / 21 skipped；`flutter analyze` 0 issue。判定仍为**候选版**。
