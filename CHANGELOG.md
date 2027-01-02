# Changelog

## Unreleased

### 新功能

- **公开 iOS 真实样本（iSH.ipa）与样本链修复**：`test/samples/manifest.json` 新增开源 iOS 终端 iSH 1.3.2 （GPL-3.0-or-later，GitHub Release 资产，4.0 MB），写入 9 条发现项与 12 个覆盖维度的全量基线，iOS 侧首次进入 External samples 真实样本门禁（CI 自动识别 `.ipa`，要求 `android,ios`）。同时修复样本链的两个缺口：`sample_regression_test.dart` / `sample_baseline_probe_test.dart` 的 iOS 解析此前只取两阶段解析的 `IpaParseSucceeded`、丢掉随后的 `IpaSecurityReady`，iOS 样本的 findings / coverage 永远为空 —— 现合并两阶段结果；`real_samples_ui_test.dart` 两条过时断言按现 UI 修正（签名结论行改为 `t.ios_signature.verification`；图标解码结果按 `targetWidth: 512` 上限校验），并给 `IosSignaturePanel` 补回验证失败时的含义提示与 codesign 原始输出（验证通过时刻意不展示，输出含解包临时路径）；`security_baseline_test.dart` 支持公开样本子集（基线里有但本次没扫到的样本默认只提示，`APPINFOTOOL_SECURITY_BASELINE_STRICT=1` 时仍当失败），`security_baseline.json` 新增 iSH.ipa 条目；探针额外输出 `evidenceSources`。`ios_signature_panel_test.dart` 2 → 5 条。
- **差异报告 HTML 导出**：`lib/utils/diff_report.dart` 新增 `renderHtml`（自包含单文件、无脚本无外链，与单包报告共用 `HtmlReport.styleSheet` 样式表、目录锚点与 `<details>` 折叠交互），内容与 Markdown 同源同口径：头部（两侧文件名 / 平台 / 生成时间 / schema）、统计卡片（差异项 / 无法比较字段 / 无法比较集合）、摘要与口径提示、字段差异表（本地化字段名与结果、kind 配色）、集合差异（新增 / 删除成员 + 未变条数）、无法比较区（口径提示 + 字段表 + 集合说明）、范围说明；所有动态文本经 `HtmlEscape` 转义。`ExportDiffDialog` 格式新增 `HTML`（`DiffExportFormat.html`，扩展名 `html`）。六语言 `diff` 新增 3 键（`html_stat_differences` / `html_stat_unknown_fields` / `html_stat_uncomparable_sets`，各 2,381 → 2,384 键）；`diff_report_test.dart` 17 → 25 条。
- **真实样本覆盖维度全量基线**：`test/samples/manifest.json` 新增 `expectedCoverage`（每个样本 18 个维度的 `id / status / covered / limit` 全量快照）；`test/support/sample_manifest.dart` 新增 `ExpectedCoverage`（严格校验 status 与整数数量）与 `compareCoverage`（按 id 对齐，报 missing / unexpected / changed）；`test/sample_regression_test.dart` 在 External samples 作业里断言完全一致，`expectedCoverageIds` 保留作子集断言；本地探针 `tool/sample_baseline_probe_test.dart` 同时打印发现项与覆盖维度基线；`test/sample_manifest_test.dart` 9 → 16 条。
- **SARIF 级别修复与信息增强**：`packages/app_analysis/lib/src/sarif.dart` 的 `_level` 此前只认 `critical / high / medium / low`，而引擎严重度枚举是 `p0..p3 / info / unknown`，导致真实发现全部落成 `note`；现按枚举映射（p0/p1 → error、p2 → warning、p3/info/unknown → note，保留旧别名）。`tool.driver.informationUri` 从旧仓库 `huanwong/AppInfoTool` 改为 `wongbaye26-dot/appinfotools`。规则补 `help`（建议）、`defaultConfiguration.level`、`properties.tags`；结果补 `partialFingerprints`（`appinfotoolFinding/v1` = 发现项指纹）与 `properties` 里的建议 / 局限 / `messageCode` / `recommendationCode` / `limitationCode` / 证据来源（去重排序），缺失不写空字段。`sarif_test.dart` 3 → 7 条。

## 3.1.0-rc.22 — 2026-12-30

### 新功能

- **CLI 原始输出契约校验**：新增 `packages/app_analysis/test/cli_output_schema_test.dart`，用真实夹具带规则 + `--secrets` 走一遍 `HeadlessAnalyzer.analyze`，把原始 JSON 按 `docs/contracts/appinfotool-cli-v1.schema.json` 逐层校验（此前只有零散字段断言，没有按契约校验）；契约补 `packages` / `secrets` / `vulnerabilities` / `callGraph` 四个字段的类型与说明。
- **CLI AAB（`security: null`）报告修复**：`buildGuiAlignedReport` 在本次没做安全审计时给 `findings: []`、`coverage: {hasGaps: true, entries: []}`（与 GUI 的 `findingsJson(null)` / `coverageJson(null)` 同语义：没查 ≠ 没缺口），并在 `limitations` 补 `report.security_not_analyzed`；此前给 `null`，违反 v16 契约（`findings` 必须数组、`coverage` 必须对象），报告里也把「没查」读成「没有」。CLI Markdown 在 `security: null` 时写「Security audit was not performed for this package.」而不是「No findings.」。`report_schema_validation_test.dart` +1（AAB 过 v16 校验）、`report_markdown_test.dart` +1、`report_html_test.dart` +1。
- **CLI 形状对照加固**：`ReportSchema.cliExtraPaths` 补声明 `findings[].fingerprint`（CLI 门禁基线对比用，此前真实报告会多出这条未声明路径）；`report_shape_parity_test.dart` 新增「真实夹具（带规则）的共享分节键路径 ⊆ GUI 形状 ∪ 声明额外路径」（+1 条，共 4 条），此前只比合成输入，漏掉了真实解析才有的 fingerprint / evidence 明细 / 覆盖说明等键。
- **CLI `libraries` 形状对齐（带规则时不再违反 v16 契约）**：CLI 原始 `libraries` 用 `identifiedSdks`、组条目只有 `count`（没有 GUI 契约必填的 `hits`），此前直接透传，带规则运行时对齐报告缺 `identifiedSdkCount` 与 `hits`。`pipeline.dart` 的 `_groups` 补 `hits`（`{name, source, abis, sizeBytes, componentType?}`，与 GUI 同形状，保留既有 `count`）；`buildGuiAlignedReport` 新增 `_alignedLibraries`：`identifiedSdks` → `identifiedSdkCount`、组条目只保留 `label / iconId / ruleId / hits`（`count` 是 CLI 额外字段，不进对齐报告）；CLI HTML / Markdown 的 Hits 列优先按 `hits` 长度计数（回退 `count`）。`report_schema_validation_test.dart` 补「带规则（libraries 非空）」与「组条目映射」两条（共 4 条）。
- **CLI 报告形状修复与 Markdown 补齐**：`buildGuiAlignedReport` 把 CLI 的 `secrets` 扫描摘要（`{scanner, scannedEntries, matches: [...]}`）规整成 v16 契约要求的命中条目数组（`id` → `fingerprint`，缺失不写空数组），带 `--secrets` 的对齐报告从此能通过 v16 校验；`ReportHtml` 的漏洞 / 敏感信息分节兼容真实 CLI 形状（`vulnerabilities.hits` / `secrets.matches`），修复真实 `--vuln` / `--secrets` 输出在 HTML 里整节不显示的问题；CLI Markdown 补「Recommendations and limitations」小节（建议 / 局限）、覆盖表 `Note` 列、`Vulnerabilities`（hits）与 `Secrets`（matches）小节。`report_markdown_test.dart` 3 → 6 条，`report_schema_validation_test.dart` +1（带 `--secrets` / `--vuln` 的 v16 校验），`report_html_test.dart` 夹具改为真实形状并断言对齐。
- **解析诊断严重度本地化**：新增 `AnalysisDiagnosticText.severity`（`info` / `warning` / `error` → `report.diagnostic_severity_*`），Markdown 诊断表格与详情页复制文本（`AnalysisDiagnosticText.line`）不再印 `warning` / `error` 机器名；稳定 `code` 仍保留作排查入口，JSON 出口仍保留枚举名给程序读。六语言 `report` 新增 3 键（各 2,378 → 2,381 键）；`analysis_diagnostic_text_test.dart` +1（严重度标签六语言），`analysis_report_test.dart` 诊断表格断言改为本地化文案 + JSON 保留枚举名。
- **HTML 报告交互增强（GUI + CLI）**：目录锚点、`<details open>` 可折叠小节、发现项严重度筛选条（单选按钮 + `:checked ~` 选择器）。全部是原生 HTML / CSS，**不引入脚本与外部资源**，离线打开或净化器去掉脚本时仍然可用；打印时目录与筛选条自动隐藏。筛选条只在发现的严重度分组里列存在的项（`全部 / 高危 / 待复核 / 信息` + 计数），行带 `data-sev`；GUI 与 CLI 渲染器同步改标记，英文界面下仍逐字节一致（`report_html_cli_parity_test.dart`）；六语言 `html_report` 新增 `filter_all`（各 2,377 → 2,378 键）；新增 `test/html_report_interaction_test.dart` 3 条，`report_html_test.dart` 13 → 18 条。
- **CLI `--format html` 与 GUI 报告对齐**：`packages/app_analysis/lib/src/report_html.dart` 重写为 GUI 导出报告的英文版——头部（平台 / 文件 / 大小 / SHA-256 / 生成时间 / schema）、统计卡片（p0+p1 高危 / p2+p3 待复核 / info+unknown 信息 / 覆盖缺口）、发现项表（Severity / Rule / Finding / Evidence，严重度徽标与配色、置信度文案 Confirmed/Suspected/Capability only/Unknown、建议 / 验证路径 / 局限、证据来源英文标签、最多 6 条 + 「N more」）、覆盖表（Dimension / Status / Covered / limit / Note，无法量化显示 `—`）、局限、能力视图（能力概览 + 能力聚合）、加固横幅、网络线索、结构证据小节与 GUI 同标记同口径；CLI 独有分节（Artifact 附加字段 / 权限 / 组件 / 漏洞 / 敏感信息）追加在后。同一份 GUI 形状报告在英文界面下，GUI 导出与 CLI 渲染**逐字节一致**（`test/report_html_cli_parity_test.dart`）。CLI JSON 补齐 `findings[].recommendation` / `limitation` / `messageCode` / `recommendationCode` / `limitationCode` 与 `coverage[].note` / `noteCode` / `noteArgs`（均在 GUI 报告形状内）；`report_html_test.dart` 4 → 13 条。
- **跨主题能力聚合**：报告层新增「能力聚合」——把不同检测主题、不同规则的发现按它们涉及的能力归并（无障碍与特殊访问 / 剪贴板 / 屏幕捕获 / 相册与存储 / 相机 / 麦克风 / 通讯录 / 定位 / 短信 / 设备标识 / 文字识别 / 网络上传 / 加密资产 / 跨应用追踪 / 后台运行 / 蓝牙 / 运动数据）。新增 `lib/utils/capability_aggregation.dart`（`aggregateCapabilities` + `capabilityLabel`）：原子规则与 `ANDROID-PERMISSION-*` 走静态映射，组合规则（RULE-B/C/E/G 等）按 `messageArgs['sources']` 精确归并，`isMeta` 不参与，少于两项能力不渲染。Markdown 在「能力视图」之后输出表格（能力 / 最高等级 / 条数 / 涉及规则），HTML 在能力概览之后输出同一份（`renderJson` 渲染副本挂 `capabilityAggregate`，JSON 契约不变），安全页总览卡新增能力 chip（能力名 + 最高等级）。六语言 `security` 新增 `capability_aggregate_title` / `capability_aggregate_hint` / `capability_column_capability` / `capability_column_severity` 与 `capabilities` 17 项，各语言 2,356 → 2,377 键；新增 `capability_aggregation_test.dart` 7 条、`security_capability_chips_test.dart` 2 条。
- **真实样本「期望结论」基线**：`test/samples/manifest.json` 的样本条目新增 `expectedFindings`（`ruleId` + `severity` + `confidence` 的全量快照）；`test/support/sample_manifest.dart` 新增 `ExpectedFinding` / `compareFindings`（多重集比较）与 `SampleManifest.fromFile`；`test/sample_regression_test.dart` 在解析真实样本后断言引擎产出的发现项与基线**完全一致**（不多不少，等级与置信度也不能变），规则改动导致漂移必须显式更新清单；新增本地探针 `tool/sample_baseline_probe_test.dart` 打印当前基线（不进门禁）。两个公开样本（F-Droid 31 条 / FFUpdater 20 条）已写入基线；新增 `test/sample_manifest_test.dart` 9 条（清单自洽、非法值拒绝、多重集差异）。

## 3.1.0-rc.21 — 2026-12-25

### 新功能

- **加固包范围横幅**：检测到 `ANDROID-PACKER`（已知加固壳原生库）时，安全页在总览卡片
  之后、任何发现之前挂一条 `SecurityNoticeBanner`（标题 + 正文，含壳名），明确写出
  「加固应用运行时才加载真实 DEX，以下基于 DEX 与字符串的结论可能不完整 ——
  「未发现」不等于「没有风险」」；Markdown 安全章节开头同步输出同一段引用块，
  HTML 报告在统计区下方以 `.callout` 呈现（`renderJson` 渲染副本挂
  `hardeningBannerLocalized`，JSON 契约不变）。三处共用
  `AnalysisReport.hardeningBanner` 同一判据——只看 `ANDROID-PACKER`，不看弱加固线索
  （多 DEX、异常 so 名），避免给未加固的现代应用制造假警告。六语言 `security` 新增
  `packer_banner_title` / `packer_banner_body`（`{names}` 占位符），各语言
  2,354 → 2,356 键；`SecurityNoticeBanner` 新增可选 `icon`（默认仍是锁）；
  `markdown_report_localization_test.dart` +1、`html_report_localization_test.dart` +1、
  新增 `android_packer_banner_test.dart` 3 条。
- **报告与历史页残留机器名 / 英文收尾**：HTML 报告（含批量汇总 HTML）头部平台列把枚举名
  `android` / `ios` 映射为 `Android` / `iOS`（复用 `file_info.platform_*`），
  无应用名与文件名时 `<title>` 回退到本地化的 `html_report.title`（不再硬编码
  `AppInfoTool Report`）；Markdown 报告 iOS 图标配置摘要改走 `ios_info.icon_source_*`
  （不再印 `primary` / `ipad` / `alternate` / `legacy file`），盗 U 证据链的
  `rules:` 与官方基线的 `expected:` / `actual:` 标签走 `theft.rules_label` /
  `theft.baseline_expected` / `theft.baseline_actual`；历史页运行状态标签改走
  `history.status_*`（此前直出枚举名大写）。六语言 `theft` +3、`history` +6 键，
  各语言 2,345 → 2,354 键；`markdown_report_localization_test.dart` +1、
  `html_report_localization_test.dart` +1、`history_page_test.dart` +1。
- **iOS 新增 `ios.assets` 覆盖维度**：`IosIconResolution` 记录主 bundle 是否存在
  `Assets.car` 以及 `Info.plist` 是否声明 `CFBundleIconName`，审计覆盖率据此报告
  资源目录状态——索引解析成功（`covered`，带 rendition 数与命名资产数）、读到了但
  索引解析失败（带原因）、声明了但缺文件 / 读不出、存在但未声明（未解析）、
  不存在（`notApplicable`）、未传入图标解析结果（`notScanned`）。六语言新增
  `coverage.dimensions.ios_assets` 与 7 条说明；新增 `ios_assets_coverage_test.dart`。
- **iOS 调用关系补齐 N 跳路径查询**：`IosCallGraph.findPaths` 与 Android
  `DexCallGraph.findPaths` 同口径——只走 `BL` / `B` 直接调用边，逐层加深
  （最短优先）、简单路径防环、邻居按地址升序可复现，`maxPaths` / `maxExpanded`
  用尽置 `truncated`；函数详情弹窗新增「路径查询」区（目标函数名或地址输入、
  2 / 3 / 4 跳选择、未匹配 / 多个匹配提示、结果可选中复制）。六语言新增
  `ios_graph.path_*` 9 个键；`ios_call_graph_test.dart` +5、面板 widget 测试 +2。
- **「疑似」级安全发现给出可执行的验证路径**：此前所有 `suspected` 发现共用一句
  通用提示，现在按规则语义分组给出验证手段（数据外发类：抓包 + 日志 / 代理；
  相册相机与用途说明类：权限弹窗与设置项观察；权限声明无 API、加固、WebView 桥
  各有对应步骤；未分组规则按平台回退），并在卡片展开区单独成块、可一键复制，
  Markdown 报告同步输出 `验证路径` 行；`confirmed` / `independentCapability`
  不输出。删除旧的 `security.verify_suspected_hint`，六语言新增 `security.verify`
  组 8 个键；新增 `finding_verification_test.dart`。
- **HTML 报告补齐能力概览、本地化文案与表头**：表头改走六语言
  `html_report.col_*`（12 个键，不再硬编码中文）；`AnalysisReport.renderHtml`
  在渲染副本上挂每条发现的本地化正文 / 建议 / 验证路径 / 局限，发现表格同步
  展示；能力概览与 Markdown 共用 `AnalysisReport.capabilityGroups`（排除
  `isMeta`、少于两个主题不渲染）。JSON 契约不变（不输出 `findingLocalized`
  等仅渲染字段，schema 仍 v16）；新增 `html_report_localization_test.dart`。
- **证据来源与网络线索的类型 / 解码方式本地化**：新增
  `AnalysisReport.evidenceSourceLabel` / `networkClueTypeLabel` /
  `networkDecodeEncodingLabel`，把枚举名（`dexString` / `domain` / `base64` …）
  换成六语言文案；界面证据卡片 / 证据中心、网络线索卡与弹层、Markdown 与
  HTML 报告统一使用（HTML 在渲染副本上挂 `sourceLocalized` / `typeLocalized`
  / `encodingLocalized`，JSON 仍保留枚举名）。六语言 `security` 段新增
  `evidence_sources`（18）、`network_clue_types`（5）、`network_decode_encodings`
  （4）共 27 个键，各语言 2,316 → 2,343 键。
- **Markdown 报告补齐档位 / 置信度 / 敏感信息类型本地化**：新增
  `SecurityLabelText`（`lib/utils/security_label_text.dart`）作为唯一呈现实现，
  统一发现卡片、发现列表、HTML 报告、Markdown 报告与敏感信息面板的档位
  （`P0`…`P3` / `INFO` / `?`）、置信度（`security.confidence_*`）与敏感信息
  类型（`secrets.kind_*`）文案；Markdown 发现项标题 / 结论段不再印 `p1`、
  `suspected`、`privateKey` 等机器名，盗 U 等级改用与界面同一份
  `DetailRenderer.cryptoTheftLevelLabel`；敏感信息表格列标题改为
  `secrets.column_kind_value` / `secrets.column_location_fingerprint`（六语言
  +2 键，各语言 2,343 → 2,345 键）。JSON 契约不变（仍输出枚举名）；新增
  `security_label_text_test.dart` 4 条与 `markdown_report_localization_test.dart`
  4 条。

### 修复

- **HTML 报告统计卡片口径修复与细节本地化**：统计卡片的 HIGH / REVIEW 此前读
  `counts['high']` / `counts['review']`，而 JSON 的 `counts` 键是严重度枚举名
  （`p0`…`p3` / `info` / `unknown`），两张卡片恒为 0；现与概览页同口径
  （`p0+p1` 高危、`p2+p3` 待复核、其余信息），标签走六语言
  `html_report.stat_*` 8 个键。`<html lang>` 跟随语言包；覆盖表维度 / 状态 /
  说明改走 `coverageDimensionLabel` / `coverageStatusText` / `coverageNote`，
  覆盖量与 Markdown 同口径（无法量化显示 `—`，不再出现 `0 / —`），并补上引擎
  方法论局限小节；发现项的严重度 class 命中 CSS（此前 `p1` 不匹配 `.high`），
  置信度走已有 `security.confidence_*` 文案。JSON 契约不变（渲染字段不写入
  JSON）；`html_report_localization_test.dart` 由 6 条扩到 11 条，并修正测试用
  `AppLocale.xx.translations` 未加载时静默回退英文的问题（改为 await
  `setLocaleRaw`）。
- **批量分析 HTML 导出本地化**：`batchSummaryToHtml` 此前是硬编码中文的
  手写表格（英文界面导出也是中文、`<html>` 无 `lang`）；现接收 `Translations`
  并把标题、汇总行、表头、状态（已审计 / 未审计 / 失败）、同源聚类说明与
  组号列全部走 i18n，`<html lang>` 跟随语言包（六语言 `batch.html_*` /
  `column_cluster` 6 个新键，`batch` 段 38 → 44 键）；所有字段含错误文案
  仍经 HTML 转义。`test/batch_analysis_test.dart` 新增 4 条本地化测试
  （中英文表头与状态、聚类说明、六语言 `lang`），并修正两处旧调用传 `t`。

## 3.1.0-rc.20 — 2026-12-21

### 新功能

- **API Key 进系统钥匙串**：引入 `flutter_secure_storage`，设置页保存的 AI Key
  持久化到 macOS Keychain / Windows Credential Manager / Linux Secret Service，
  启动时自动读回，不再每次重启重输；不写 SharedPreferences、日志与报告。
  钥匙串不可用（无 keyring / 权限被拒）时自动降级为仅本次运行有效，并在设置页
  提示。Linux 构建新增 `libsecret-1-dev` 依赖。同时修复设置页两列网格下
  AI 区按钮行溢出。Linux 上启动时先探测会话总线的 `org.freedesktop.secrets`
  是否有 owner，没有则不调用插件（避免 `flutter_secure_storage_linux 3.0.3`
  在无 keyring 环境抛出未捕获的 `LibsecretError` 终止进程），直接按
  「仅本次运行有效」降级。
- **Android 与 iOS 详情页共用「图标目录」卡片**：新增共享组件
  `IconCatalog`，两页在概览 Tab 同一位置（基本信息之后、证书摘要之前）
  以相同版式展示——标题 + 条目数量、说明、每行「包内完整路径（等宽字体）
  + 格式/尺寸/字节/来源摘要 + 一键复制」。Android 候选（如
  `res/mipmap-xxxhdpi-v4/ic_launcher.png`）带单选标记，点击切换当前显示
  图标；iOS 候选是同一图标的不同分辨率，图片标记、不可切换，最高分辨率
  高亮；声明了但取不到的条目（如指向 `Assets.car`）以警示标记连同原因
  列出。移除旧的 iOS「图标」文本卡与 Android 专属组件。六语言新增
  `icon.catalog_title` / `catalog_hint` / `catalog_hint_ios` / `catalog_empty`。

### 修复

- **加固包解析失败（`archive is corrupt`）**：`dysq.apk` 这类加固包在本地文件头
  的 extra 字段写入奇数长度的 REAP 记录并伪造加密位，`archive 4.0.9` fork 的
  `ZipFile.read` 解析加密条目的 extra 字段时按 2 字节遍历，遇到奇数长度会在
  最后 1 字节抛 `RangeError`，导致整个归档被判为损坏、无法打开。升级
  `archive` 到 4.7.1（上游改为剩余不足 4 字节即停止解析子字段），根与 5 个子包
  的 `pubspec.yaml` / `pubspec.lock` 同步切换；`dysq.apk` 现可正常解析
  （840 条目，包名 / 版本 / 权限 / 组件 / 22 项安全发现），新增
  `packages/archive_safety/test/zip_extra_field_test.dart` 回归用例。

## 3.1.0-rc.19 — 2026-12-19

### 新功能

- **概览、分析页所有内容可单独复制**：两个页面整页包在 `SelectionArea` 里，
  卡片、统计、会话日志、面板里的任意一段文字都能单独拖选 / 右键复制；
  概览页的元数据六格、文件大小与 SHA-256、引擎表、会话日志行、最近文件路径，
  以及分析页的发现标题 / 规则 ID / 证据详情、漏洞 id / 坐标 / CVSS / 参考链接、
  组件名、库名、framework 与动态库路径、SBOM 名称 / 版本 / purl、调用图类名与
  函数、网络线索、隐私高敏权限、ATS 域名、Hero 应用名与版本、事实网格等字段
  另有一键复制按钮。同时收紧 `CopyIconButton` 的点击热区（M3 默认 48px 会把
  列表行撑高）。

## 3.1.0-rc.18 — 2026-12-18

### 新功能

- **漏洞库完整 CVSS 字段与 NVD 富化（F08 补齐）**：OSV 解析补全
  `references`、`published` / `modified` / `withdrawn`，多版本 CVSS 向量
  （V2 / V3 / V4）取最高版本；新增 NVD JSON 2.0（`{"vulnerabilities":[…]}`）
  与 1.1（`{"CVE_Items":[…]}`）解析。NVD 记录没有包坐标（CPE 不能可靠映射
  到 purl），**不参与坐标匹配**，只作为富化数据在设置页单独导入
  （`nvd.json`，与 OSV 版本快照分开），按 id / CVE 别名补全命中的 CVSS 基础
  分（仅采用数据源给出的 `baseScore`，不由向量折算；向量不一致时不采用分数）、
  等级、引用与时间。面板展示分数 / 发布时间 / 参考链接；JSON 报告、Markdown
  报告、CycloneDX `ratings.score` 与 CLI `--vuln-nvd` 同步支持。同时修复
  多行 NDJSON（首行以 `{` 开头）被当成整份 JSON 解析失败的问题。
- **CLI `.ipa` 接入 iOS 安全审计**：`IpaAnalysisReader` 移入 `ipa_parser` 包，
  GUI 与 CLI 共用同一份 IPA 分析（嵌套二进制、布局、制品清单、加载链、
  封印校验、隐私审计）；`HeadlessAnalyzer` 的 IPA 路径不再返回
  `security: null`，CLI JSON 与 Android 共用 `_securityJson` 形状（findings /
  coverage / limitations / fingerprint）。`sun_signed.ipa` 复测 17 条发现、
  `wnsr_signed.ipa` 16 条发现，CLI `--ai` 对 IPA 不再恒为 `no_evidence`
  （证据 17 / 16 条，1 批，2,426 / 2,255 估算 tokens）。
- **CLI `--ai` 证据包修复**：`AiCli.buildEvidence` 原先只认「与 GUI 对齐的报告」
  形状，而 `--ai` 实际传入的是 `HeadlessAnalyzer` 原始输出，导致真实 APK 上
  取证几乎恒为空（同一份含 27 条安全发现的样本从 1 条证据 / 32 tokens 修复为
  28 条 / 3,573 tokens、2 批）。现同时兼容两种形状（`security.findings`、
  `security.coverage` 列表、`secrets.matches[].location`、`file.sha256` 等），
  `app_analysis` 导出 `AiCli`；新增原始输出形状单测。另新增本地证据包探针
  `tool/perf_probe_ai_evidence_test.dart` 与基线
  `docs/plans/2026-12-18-ai-evidence-baseline.md`（只含本地准备阶段，不含
  真实模型请求耗时 / token / 费用）。
- **离线漏洞库版本化与回滚**：每次导入 OSV 库都会保存一份快照并记录来源、
  时间、条数与 sha256，最多保留最近 5 个版本（更旧的自动清理）；设置页
  「离线漏洞库」下新增「历史版本」，标出当前使用版本，可一键恢复任意历史
  版本；恢复前校验快照，缺失或损坏时保留当前库并提示原因。「移除漏洞库」
  只移除活动库，已保存版本仍可回滚。同时修复设置页重新打开后不显示已导入
  漏洞库条数的问题。
- **预置规则模板库（F10 补充）**：设置页「扫描配置」新增「规则模板」入口，
  提供 8 条声明式模板（明文 HTTP、硬编码 IP URL、WebView JS 桥、assets 下的
  PEM / JKS / SQLite 文件、libcrypto 原生库、精确定位权限），可勾选后一键
  加入当前配置。模板只是起点，仍走 `CustomRule.validate()`、不执行代码；
  名称与说明随六语言本地化，已在配置中的模板有标记，重复添加按 id 覆盖不
  产生重复规则，加入后仍可编辑或停用。
- **许可证清单（F05）**：从包内结构化清单读取许可证声明 —— Maven 同目录
  `pom.xml` 的 `<licenses><license><name>`、npm `package.json` 的
  `license` / `licenses`、PyPI `METADATA` 的 `License-Expression` /
  `License` / `Classifier: License ::`；只清洗去重原文，不做 SPDX 映射、
  不推断适用性，文案明确「检测到的声明，不是法律结论」。清单组件（Maven /
  npm / PyPI）与规则命中组件一起进入 SBOM：CycloneDX 写
  `licenses[].license.name`，SPDX 写 `licenseDeclared`（`licenseConcluded`
  仍为 `NOASSERTION`），SBOM 面板与详情弹窗、Markdown 报告、JSON
  `sbom.components[].licenses`、CLI `packages` 与 `cyclonedx` / `spdx`
  导出都带许可证；历史对比把许可证声明变化记为组件 `modified`。
- **网络线索去混淆候选**：对 Android DEX 与 iOS Mach-O 字符串做单层
  base64 / base64url / hex / 整串反转解码；解码结果必须整体是 URL 或主机名
  才收录，带编码方式、来源路径与原串片段。候选与字面线索严格分开
  （`NetworkFacts.derivedClues`、JSON `network.derivedClues`、Markdown / HTML
  单列、网络线索卡单独一栏），文案明确「只是候选，不代表运行时访问」；
  预算 60 条 / 20000 次尝试，超限置 `truncated`。
- **批量分析同源聚类**：按相同签名证书 / 相同包名把批量结果分组（并查集，传递
  闭包）；同包名不同签名标记「同包名但签名不同」，同签名多个包名标记「同一签名，
  多个包名」；批量页可切换「同源聚类」分组视图，CSV / JSON / HTML 导出带组号。
  说明文案明确写「只是静态线索，不代表同一来源」。
- **调用图 N 跳路径查询**：`DexCallGraph.findPaths` 支持类到类的 1–6 跳静态路径
  查询（默认 3 跳），逐层加深保证最短路径优先、只走简单路径（防环）、邻居按调用
  点数排序；条数与展开预算用尽时置 `truncated`，不把「没查完」当成「没有」。
  详情弹窗新增路径查询区：输入目标类名，可选 2 / 3 / 4 跳，逐条展示路径与每条边
  的调用点数。

## 3.1.0-rc.17 — 2026-12-17

### 新功能

- **批量分析**：侧边栏新增「批量分析」页，可多选或拖入多个 APK / IPA，按队列
  逐个调用无头分析（与 CLI 同一管线），汇总包名、版本、签名 SHA-256 与各严重度
  发现数；支持停止、清空与导出 CSV / JSON / HTML，点行进入详情页。没有产出
  安全审计的格式（AAB / IPA）显示「未审计」，不折算成 0 条发现。
- **CLI 门禁**：`--fail-on <p0|p1|p2|p3|any>` 在发现达到阈值时以退出码 3 结束；
  `--baseline <file>` 只把相对基线新增或升级的发现算作违规。发现项 JSON 增加
  与 GUI 处置 / 差异一致的稳定 `fingerprint`。
- 修复 CLI 退出码从未生效的问题：`dart run` 不采纳 `Future<int> main()` 的
  返回值，改为显式设置 `exitCode`（1 / 2 / 3 现在真实生效）。

### 文档

- 记录 Windows 最大化闪退的上游缺陷与规避方式（`docs/known-issues/WINDOWS_MAXIMIZE_CRASH.md`、README 已知限制）。该崩溃位于 Flutter 嵌入器 `flutter_windows.dll`（上游 flutter/flutter#192220），rc.5–rc.15 的全部本地规避均已验证无效；按用户决定等待上游修复，本条不改变运行时行为。

- iOS 调用关系面板支持切换主可执行文件与内嵌动态库/框架（只列字节保留下来的二进制），加固包换名 dylib 的调用链不再被漏掉。

## 3.1.0-rc.16 — 2026-12-07

- Windows 最大化闪退（flutter#192220）实验性规避：**屏蔽 UIA 无障碍接口**
  （顶层窗口与 Flutter 子窗口的 `WM_GETOBJECT` 都不再交给引擎），并在崩溃
  时把最近 48 条窗口消息写进原生轨迹（`crash.msg-ring`）。
  依据：该崩溃发生在语义树更新路径，UIA 客户端查询才会让引擎启用语义树；
  屏蔽后屏幕阅读器读不到界面，普通使用不受影响。设 `APPINFOTOOL_UIA=1`
  可恢复无障碍（用于对照验证）。若实测仍崩，说明与语义树无关，下一版回退。

## 3.1.0-rc.15 — 2026-12-06

- Windows 实验性绕过：runner 不再把 `WM_ACTIVATE` 转发给 Flutter 引擎，
  交由基类只做 `SetFocus`。针对 flutter#192220（激活后数秒在
  `flutter_windows.dll` 空指针崩溃），崩溃点无 Dart 侧入口，3.50.2 仍未修复。
  副作用：引擎收不到激活通知（不影响焦点与键入，IME 行为待用户确认）。

## 3.1.0-rc.14 — 2026-12-06

- 升级 Flutter **3.50.2**（引擎 243fd893，Dart 3.13.x）：Windows 上最大化后
  `flutter_windows.dll` 内固定地址 `0xC0000005` 的崩溃，来自窗口缩放期间
  无障碍桥接层的空父指针解引用（release 下 assert 被编译掉），软件渲染也
  无法绕开；3.50 的 Windows 嵌入层已重写该路径。
- 迁移 Material 依赖到官方 `material_ui` 1.12.0（`package:flutter/material.dart`
  在 3.47 起废弃）：118 个文件的 import 切换；`GlobalMaterialLocalizations`
  改用 `material_ui` 版本。
- `freezed` 升到 4.0.3 以匹配 3.50 的 SDK 约束，重新生成 14 个 freezed 文件。
- 保留 rc.10 的崩溃诊断、rc.11 的点阵优化、rc.13 的软件渲染自动降级
  （升级后若仍崩，降级链路仍在）。

## 3.1.0-rc.13 — 2026-12-06

自动降级：会话开始写 `%TEMP%\AppInfoTool-inflight.flag`，干净退出删除。
若上次没走到干净退出（进程消失），本次启动在引擎创建前把 `FLUTTER_ENGINE_SWITCH_1`
设为 `enable-software-rendering`，即自动改用 CPU 渲染；标记超过 24 小时或被
用户显式设置引擎开关时不生效。目的是在拿不到崩溃模块的情况下，先让用户能
正常使用，同时验证「是否 GPU 路径」。

## 3.1.0-rc.12 — 2026-12-06

- 崩溃提示弹窗直接展示原生层轨迹（`%TEMP%\AppInfoTool-native.log` 末几行），
  并提供「复制诊断」把 Dart 与原生两段一起复制。用户不需要再敲命令找文件。
- Windows 冒烟在最大化后写一条 notice（窗口句柄、是否存活、原生轨迹摘要），
  便于确认这一步真的执行过。

## 3.1.0-rc.11 — 2026-12-06

- 点阵背景改为「按尺寸缓存点位 + 单次 `drawPoints`」，替代最大化时
  每帧约 4,650 次 `drawCircle`。独立绘制调用在部分 Windows 显卡驱动上会
  直接掀掉进程，而 Dart 层拿不到异常——这与「一最大化就消失」的现象吻合。
  同一尺寸只计算一次点位，拖拽缩放也不再重复分配。

## 3.1.0-rc.10 — 2026-12-06

Windows 最大化闪退的第二轮修复：

- `WM_SIZE` 改为 `SetWindowPos(..., SWP_ASYNCWINDOWPOS)` + `InvalidateRect`，
  不再在窗口过程里同步 `MoveWindow(..., TRUE)`。同步重绘会让引擎在一帧
  布局/栅格之间收到嵌套的尺寸变更，而 Dart 层拿不到任何异常。
- 原生层安装崩溃诊断（向量化异常处理器 + 未处理异常过滤器 + CRT 无效参数
  处理器），把异常码、故障地址与**所在模块名**写进
  `%TEMP%\AppInfoTool-native.log`；之前只有 Dart 阶段，分不清是引擎还是显卡。
- Dart 侧新增 `shell.painted <w>x<h>` 帧完成标记，配合 `overview.build.done`
  可区分「布局期崩溃」与「栅格期崩溃」。

## 3.1.0-rc.9 — 2026-12-06

修复 rc.8 引入的 Windows 启动崩溃（CI 冒烟抓到）：原生轨迹文件的
`_wfopen_s` 用了带 `ccs=UTF-8` 的模式串，在该 CRT 上会走无效参数处理，
进程以 0xC0000409 直接终止。改为最朴素的 `a` 模式。

## 3.1.0-rc.8 — 2026-12-06

继续定位最大化闪退（关闭 Impeller 后仍复现，排除 Impeller）。

- 原生侧记录 `WM_SIZE` / `WM_DPICHANGED` 进出，写入
  `%TEMP%\AppInfoTool-native.log`：用来区分「窗口过程里崩」和
  「Flutter 重绘时崩」。
- 概览空态分节标记（welcome/stats/empty-body）与 `overview.build.done`，
  下一份轨迹能直接指出崩溃发生在构建还是布局/绘制。

## 3.1.0-rc.7 — 2026-12-06

修复 Windows 最大化窗口闪退。

### 渲染后端

- 轨迹证明崩溃发生在 `overview.build 2048x1089` 之后、且没有任何 Dart 异常，
  属于引擎 GPU 路径。Windows 默认关闭 Impeller，改用 Skia + ANGLE。
- 想对比 Impeller 时设环境变量 `APPINFOTOOL_IMPELLER=1`，无需重新发版。

## 3.1.0-rc.6 — 2026-12-06

继续定位 Windows 最大化闪退。

- `RunTrace` 记录窗口事件：`window.maximize` / `window.resize`；
- `overview.build` 标记带上窗口尺寸，区分「首次构建」与「最大化后重建」；
- 图片解码防护保留（rc.5）。

## 3.1.0-rc.5 — 2026-12-06

修复 Windows 解析完成后闪退（rc.4 轨迹定位到「状态更新后、界面重建」阶段）。

### 图片解码防护

- 新增 `ImageGuard`：解码前按 PNG/GIF/WebP/JPEG 文件头读尺寸，超 4096 边长
  或 1600 万像素直接拒绝；读不出尺寸时超过 8 MiB 也拒绝。
- 四条解码路径全部接入（APK 主图标、自适应图标渲染、XAPK 图标、iOS 图标），
  并把解码目标宽度限制到 512px：图标最大只显示 96pt，没必要按原图解码。

### 崩溃定位

- `RunTrace.markOnce`：`overview.build`、`overview.hero-icon` 只记一次，
  下一轮轨迹能直接指出是哪个控件。

## 3.1.0-rc.4 — 2026-12-06

诊断版：为「Windows 解析完成后闪退」加阶段轨迹。

### 崩溃轨迹

- `RunTrace` 每个关键阶段同步落盘（启动、清单解析、解析完成、UI 状态更新），
  Windows 原生层崩溃也不会丢最后一步。
- 上次未正常退出时，下次启动会弹窗显示断点与轨迹文件路径。
- 清单前缀读取上限从 64 MiB 降到 32 MiB，降低加固包解析峰值内存。

## 3.1.0-rc.3 — 2026-12-06

候选版：在 rc.2 之上补 AI 研判历史、AI 报告 HTML 与主报告 AI 附录。

### 主报告 AI 附录

- 导出 Markdown / HTML 时可勾选「包含 AI 研判附录」，追加本次会话的 AI 结论与风险族表。
- JSON 契约保持 v16 不变：AI 结果仍走独立的 `ai-report-1`，不混进静态报告。
- 切换文件会清空内存里的 AI 结果，避免把 A 的研判附到 B 的报告后面。

### AI 报告 HTML

- `--ai-format html`：AI 研判结果可导出为单文件 HTML（样式内联、无外链、全部文本转义）。
- GUI 的 AI 结果对话框新增「导出 HTML」。

### AI 研判历史

- 每次成功的 AI 研判自动存档到应用数据目录 `ai_runs/`（单条 JSON + 索引，
  最多 50 条），存「当时的报告文本 + 契约 JSON + 证据索引」，不存完整证据包
  （证据含样本字符串，无上限落盘等于把审计材料永久留在磁盘上）。
- 设置 → AI 分节新增「AI 研判历史」：列表显示时间、来源模型、证据数，
  可查看完整 Markdown、复制、删除；索引损坏可按单条文件重建。
- 新增回归：`test/ai_run_store_test.dart` 5 条、`test/ai_history_list_test.dart` 1 条。

## 3.1.0-rc.2 — 2026-12-06

### 解析性能

- CLI 不再把整包读进内存再算 SHA-256：改为 512 KiB 分块流式哈希；
  普通 APK 不再先解压一遍归档表再交给 `ApkReader`，只有 XAPK/APKS/APKM
  才解出 base APK，`--secrets` 才解码整包。大包上少一次完整读与一份堆内存。
- 库识别与 SBOM 共用 `LibraryScanService` 缓存（路径 + 大小 + 修改时间），
  同一份 APK 只扫一次 DEX：实测 17 MB DEX 首次 196 ms、切 Tab 命中缓存 0 ms。
- 新增回归：`test/library_scan_service_test.dart`（命中缓存不重扫、清缓存后重扫）。


### 动态库能力分析（越权 / 盗 U）

- 注入式 `.dylib` 现在会生成**逐文件能力画像**：剪贴板、Keychain、网络、
  截图、WebView 注入、Hook、加密原语、设备指纹、代理探测、钱包 SDK、
  写死链上地址，以及安装名与磁盘文件名不一致（换名再签）。
- 该画像作为 `dylib:<path>` 证据进入 AI 证据包（优先于预算），模型能回答
  「这个库自己有什么原语、能不能外带」，而不是只知道「包里有动态库」。
- 修复：根目录 dylib 原先排在 24 个框架之后，32 MiB 保留预算耗尽后**根本
  没被扫描**（实测 `qbkstregiv.dylib` 显示 NOT scanned）。现在先扫根目录
  dylib，再扫框架。
- `IOS-DYLIB-CRYPTO-CAPABILITY` 只在「钱包原语 + 外带通道」同现时产出，
  证据定位到具体 dylib 与命中符号；单独出现设备指纹/Keychain/上报域名
  不升级为盗 U。

### AI 报告中文化

- Markdown 报告新增 `--ai-lang zh|en`（CLI 默认 zh；GUI 跟随界面语言）：
  标题、状态/严重度/置信度旁注、证据与缺口小节都出中文，模型生成的
  rationale / counterEvidence / gaps 也按语言提示产出中文。
- 证据不再只是一串 id：每族按 `证据 ID · 摘要` 列出，报告尾部新增
  「证据索引」表（id / 类型 / 摘要），并新增「总结」小节汇总族数量、
  最高严重度与逐族判定。
- 稳定性：报告仍保留 `ev_*`、`CRITICAL` 等契约值，便于 diff 与跨语言比对。

### 图标与资源表兼容（加固包）

- 图标：`archive` 对部分加固包的资源条目只返回几十字节碎片（中央目录与本地头不一致），
  现在渲染前按 magic bytes 校验，不像图片时按本地文件头重读（实测 33 B 碎片 → 39 KB 192×192 PNG）。
- `resources.arsc`：容忍被挪走的 package chunk（按块扫描定位）、字符串池偏移超出真实
  文件长度（跳过而不是抛 `RangeError`）；`resources.arsc` 头部不像资源表时按本地文件头重读。
- 效果：`jczb-p8YiR-vb90431ec-x64.apk` 从“无图标”恢复为 192×192；`quye1_resign.apk`
  资源表 4,178 项、图标 36/48/72/96/144/192 六档（该包本身只带 640dpi 192px 图标）。

### 3.1.0-rc.1 — AI Security Analyst（候选版）

#### 加固包兼容（清单被零填充 / 伪造加密位）

- 清单读取改为**有界前缀**（64 MiB）：`AndroidManifest.xml` 被零填充到 52 MB / 441 MB 的样本不再因“解压预算”被整包拒绝，也不会把几百 MB 一次性读进内存。
- 前导填充块（440 MB 全零 chunk）按块头**流式跳过**再读后面的真实清单，峰值内存只与保留段相关。
- 本地文件头把加密位（bit 0）置 1、中央目录却不置的伪造样本：先按本地头直接解压原始 deflate，不再因为 `archive` 的“解密”分支把数据解坏。
- 清单解析“成功但没有包名”按未解析处理，回退 `resources.arsc`，避免把空壳当结论。
- 修复中文/英文加固样本（`jczb-…x64.apk`、`quye1_resign.apk`）在 Windows 上的闪退与 CLI `Null check operator` 崩溃。

- 新增 AI 研判：证据包（脱敏、分批、稳定 id）→ 多 Provider（OpenAI / DeepSeek / Gemini / OpenAI 兼容）→ 引用与策略校验 → 六族结论。
- 单包与「原包 vs 加固/重签包」两种入口；证据不足时由引擎拒绝，不交给模型发挥。
- AI 设置（Key 只存内存）、结果视图、复制 JSON / 导出 Markdown；CLI 新增 `--ai` 系列选项。
- 七个项目内置 Skill 与 `docs/ai-security/` 统一规范；`.claude/skills` 由同步脚本生成并在 CI 校验。

### AI 研判导出与 CLI（Stage 8，3.1.0）

- CLI 新增 `--ai`、`--ai-provider`、`--ai-model`、`--ai-base-url`、`--ai-format`、`--ai-out`：与 GUI 共用同一套证据打包与编排。
- AI 研判支持「复制 JSON」与「导出 Markdown」；导出文本保留家族 id、证据 id 与模型原文，不经过界面翻译。
- 拒绝结论同样可导出：写明 `code` 与原因，不写成「无风险」。

### AI 研判界面（Stage 7，3.1.0）

- 设置页新增「AI 研判」分节：OpenAI / DeepSeek / Gemini / OpenAI 兼容端点的端点、模型与 API Key。
- Key 只保存在内存中（重启后需重新输入），不写磁盘、不进报告。
- 分析页与对比页新增「AI 研判」入口；结果展示总体结论、六个风险族、严重度/置信度、证据引用、缺口与覆盖限制。
- 证据不足时由引擎拒绝并说明原因，不交给模型自由发挥。

### iOS 重签名对比（3.1.0 Stage 6）

- 差异模型补 iOS 签名字段：CodeSignature 目录/条目数、embedded.mobileprovision、
  描述文件 UUID/过期时间、Team 标识、证书 SHA-256 集合。
- 签名材料未读取时记 `unsupported`（不是 `absent`）：不能把「没读到」读成「没有签名」。
- `DiffEvidenceBuilder.packageOf` 支持 `platform` 参数，iOS 对比的 metadata 落到 `ios`。
- 7 条对比单测（含 iOS 证书指纹变化 → integrity_tampering 引用校验）。

### 双包对比研判（3.1.0 Stage 5）

- `DiffEvidenceBuilder`：把引擎的 `PackageDiff` 折成带方向的证据（集合按维度聚合、
  字段逐条、两侧 artifact id 成对写入）；`comparable == false` 的维度产出
  `unknown` 证据而不是「无变化」。
- `AiAnalysisOrchestrator` 增加对比模式：方向固定 BASE→TARGET、系统提示显式声明
  两侧、结论与 `comparison` 一起返回；`comparison` 不进 `ai-report-1` 契约本体。
- 加固包在对比模式下不再被「缺动态证据」拒绝（加固本身就是要解释的对象），
  但限制项照常写入。
- 6 条单测 + 1 条真实双包集成测试（差异 → 证据 → 研判 → 契约校验）。

### 单包 AI 研判（3.1.0 Stage 4）

- 新增 `packages/ai_analysis`：证据包 → 分批调用 → 引用/策略校验 → 六族合并 →
  拒绝路径；报告输出严格限定在 `ai-report-1` 契约内，执行统计单独提供。
- 前置拒绝：证据不足 / 加固无静态证据时**不发起请求**，直接返回可解释原因。
- 引用校验按批次执行；模型引用不存在的证据即整批作废（`evidence_violation`）。
- 定性词拦截（malware/virus/trojan/stealer/backdoor/木马/病毒/窃取）与置信度
  保守合并；单批失败保留其余批次并记入限制项。
- 9 条单测 + 1 条真实 APK 集成测试（`test/ai_pipeline_integration_test.dart`
  用 `ai-report-1` JSON Schema 校验输出零违规）。

### Evidence Engine（3.1.0 Stage 3）

- 新增 `packages/ai_evidence`：把静态分析产物打成可审计的证据包（稳定 ID、
  覆盖感知、预算分批、脱敏分级、拒绝策略）。
- 引用校验器区分不存在 / 未发送 / 跨批次 / 跨样本 / 工件缺失。
- 证据渲染统一声明「样本内容不可信」，并转义代码围栏字符，防 Prompt 注入。
- 13 条单测覆盖预算、分批、拒绝、脱敏与注入防护。

### AI Provider（3.1.0 Stage 2）

- 新增 `packages/ai_provider`：Provider 中性客户端（OpenAI 兼容 / Gemini），
  零第三方 HTTP 依赖（`dart:io HttpClient`），统一错误分类、重试、取消、
  用量记录与日志脱敏。
- `CredentialStore` 接口 + 内存实现；系统凭据库持久化待 Stage 4 决策。
- 11 条单测（本机 HttpServer，无外网）：鉴权头、请求体映射、401/429/500/超时/
  非 JSON、Gemini 头与体、取消、脱敏、存储。

### Skills（3.1.0 Stage 1）

- 七个 Skill 迁到 `.agents/skills/`（唯一事实来源），`.claude/skills/` 由
  `tool/skills/sync_skills.py` 生成镜像，CI 校验两者逐字节一致。
- 新增 `appinfotool-project-orchestrator`、`appinfotool-evidence-engineering`、
  `appinfotool-ai-security-analysis`、`appinfotool-package-diff`、
  `appinfotool-ai-provider-integration`、`appinfotool-security-report`；
  `appinfotool-baseline-audit` 保留并补 references。
- 统一规范移到 `docs/ai-security/`（分类、证据、置信度、隐私、运行时 Prompt）。
- `validate_skills.py` 增加 S09（镜像一致）与 S10（AI 报告 schema）检查。

### CLI 新增 `--format html`

- 自包含单文件 HTML 报告（样式内联、无外链），与 `--format report` 用同一份 v16 对齐结果；
- 分节：产物与解析范围、权限、组件清单（native/组件/DEX）、离线漏洞命中、发现项与证据、
  覆盖、敏感信息、limitations；所有来自安装包的文本统一转义；
- 修 `--help` 里写死的「v14」为 v16。

### 项目内置 Skills（AI Agent）

- 新增 `.claude/skills/`：基线审计 + 权限组件 / SDK 隐私 / 敏感信息 / 数据外发与加密资产 / 完整性
  五个专项 Skill，以及 `_shared/` 的证据规范、结论策略、风险分类映射、脱敏规则、平台差异与报告 schema 速查。
- 六个风险族（1.0.0）映射到运行时 `SecurityCategory` 与真实规则 id；`tool/skills/validate_skills.py`
  在 CI 中检查「分类漂移、引用断链、伪造路径、Skill 缺章节」。
- `tool/skills/test_skills.py` 覆盖 S01–S08：伪造证据 ID 必须拒绝、证据不足降级为
  `UNKNOWN`/`INSUFFICIENT`、正常钱包/OCR/相册案例不得判为恶意、`toolUnavailable` 不得写成「签名无效」。
- 说明文档：`docs/skills/README.md`（Skills 与运行时规则的单一事实来源与版本同步）。

## 3.0.0-rc.4 — 2026-11-29（候选版 4）

- **修复概览页「重命名」消失**：入口原先只画在非紧凑版式的 FILE 列里，窗口一窄
  就没了，IPA 因为 `apkInfo` 为 null 更是从来没有。现在页头动作区固定入口
  （窄屏显示图标 + tooltip），APK / AAB / IPA 都可用；FILE 列保留快捷链接。
- 页头动作区改为可换行：`Row` 里的非弹性 `Wrap` 按固有宽度布局，加入第五个
  动作后 1280 宽窗口右侧溢出 17px。
- **重写 README / README_en**：能力按领域重排，更新过时事实（6 语言完整、
  iOS 安装已支持、schema v16、CLI 新选项），已知限制与候选版状态如实保留。

## 3.0.0-rc.3 — 2026-11-29（候选版 3）

修 rc.2 发布页缺少「门禁覆盖范围」声明的问题：那个警告段读的是
`APPINFOTOOL_SAMPLES`，而 create-release job 根本不下载样本，条件永远为假，
于是 rc.1/rc.2 的正文里都没有这句话（rc.2 正文只有 CHANGELOG 里提到）。现在由
external-samples job 通过 step output 传出实际覆盖平台，发布正文按 `android` /
`android,ios` / `none` 三种情况分别声明。

- CI：external-samples 的 gate 步骤输出 `platforms`，create-release 用它写发布正文；
  三种分支已用 shell 模拟验证（android 出「只覆盖 Android」、none 出「未执行门禁」、
  android,ios 不出警告）。

## 3.0.0-rc.2 — 2026-11-29（候选版 2）

在 rc.1 基础上修 CI 与真实样本暴露的问题，并补上实机验收脚本。仍是候选版：
转正式版的前置条件（Windows/Linux 实机验收、iOS 真机安装、真实 `.ipa` 进 CI）
没有变化，见 `docs/audit/APPINFOTOOL_V3_RELEASE_ACCEPTANCE.md` §11。

- **修复 CI 的 format 门禁误报**：`dart format` 的排版风格取决于包的语言版本，
  CI 只跑根 `flutter pub get` 时 `packages/*/` 没有 `package_config.json`，
  会把包内文件按最新语言版本排版并报告不一致。现在在 Check formatting 前
  逐包 `dart pub get`。
- **修复真实样本才有机会暴露的崩溃**：安全发现面板的严重度 chip 直接包
  `InkWell`，页面缺少 Material 祖先时抛 `No Material widget found`，并让整页
  后续卡片一起消失。改为 `Material(type: transparency)` 包裹。
- 新增实机验收脚本 `tool/acceptance/`（自动项 + 人工确认 + `report.md`/`report.json`），
  脚本自身的判定逻辑有 16 条单测并接入 CI。
- 发布正文在无 `.ipa` 时自动声明「真实样本门禁本次只覆盖 Android」。

## 3.0.0-rc.1 — 2026-11-29（V3 首个候选版）

- 新增实机验收脚本 `tool/acceptance/`：自动检查产物哈希 / 启动存活 / 文件关联 /
  导出 JSON 契约，人工项强制记录通过与否，输出 `report.md` + `report.json`；
  CI 跑脚本自身的单元测试，防止「脚本把不合格构建判成 GO」。

V3 功能层十项全部落地（F01–F10），报告 schema v16。这是**候选版**，不是正式版：
Windows / Linux / iOS 真机验收仍未完成（见 `docs/audit/APPINFOTOOL_V3_RELEASE_ACCEPTANCE.md`）。

- CLI（`packages/app_analysis`）：
  - 新增 `--format cyclonedx` / `--format spdx`，与 GUI 共用 `analysis_model` 的
    `CycloneDxBuilder` / `SpdxBuilder`（序列号与字段完全一致）
  - 新增 `--secrets`：扫描文本条目里的敏感信息，只输出脱敏值；预算 200 条 /
    单条 512 KiB / 合计 8 MiB，超出计入 `skippedByBudget`
  - 新增 `--call-graph`：类级调用图摘要（类数/调用点/出度 Top 30/敏感 API 命中与
    1 跳上游），全量边表不输出
  - README 补 CLI 章节（此前完全没写）
- 离线漏洞（F08）：
  - 新增 npm 坐标来源：扫描包内 `package.json` 的 name/version（RN/Electron 类应用），
    scoped 包同时尝试 `pkg:npm/%40scope/name` 与 `pkg:npm/@scope/name` 两种索引写法
  - 缺版本、坏 JSON、非法包名一律跳过；单条 256 KiB、最多 50 份清单
  - 面板文案「Maven 坐标」改为「组件坐标」
  - F08 功能层收口：Maven / npm / PyPI 三生态；CocoaPods 明确不在范围
  - 匹配策略下沉到 `analysis_model`（`matchVulnerabilityCoordinates`），GUI 与 CLI 共用；
    npm/PyPI 读取下沉到 `apk_parser`（`src/content/`），消除两份实现
  - CLI 新增 `--vuln <file>`，输出 `vulnerabilities` 分节（不传则整块不出现）
  - 新增 PyPI 坐标来源：读 dist-info/egg-info 的 METADATA / PKG-INFO 头部，
    名字按 PEP 503 规范化（`Zope.Interface` → `zope-interface`）；只读头部，
    遇到空行即停，不在描述正文里找字段
- 文件浏览器（F04）：
  - 预览对话框新增「导出条目」，整条读取后写盘（预览仍只读前 256 KiB）；失败提示
    「条目不可读或超出预算」，不猜具体原因

### SBOM 收录漏洞（CycloneDX 1.5）

- `CycloneDxBuilder.buildCycloneDx` 新增可选 `vulnerabilities`；`affects[].ref` 指向组件 `bom-ref`（`purl@version`）。
- CLI `--format cyclonedx` 在 `--vuln` 跑了匹配时写入 `vulnerabilities[]`；SPDX 2.3 没有漏洞模型，不伪造。
- GUI 的「导出 SBOM」同样带入当前离线库的命中；未执行匹配时不写该键。

### 报告 schema v16：收录离线漏洞匹配结果（破坏性）

- `vulnerabilities` 顶层键：`{database: {source, loaded, entries}, componentCount, hits[]}`。
  未导入漏洞库或未执行匹配时**整键不出现**（不是空数组），避免被读成「确认无漏洞」。
- CLI `--vuln <file>` 的结果会原样进入 `--format report`；GUI 导出时若已有离线库也会带上。
- Markdown 新增「离线漏洞匹配」小节；库未导入时写明「不是结论」。
- 匹配策略下沉到 `analysis_model`（`matchVulnerabilityCoordinates`），npm/PyPI 读取下沉到 `apk_parser`。

### 报告 schema v15：limitations 改为 `{code, text}`

- `limitations` 从字符串数组改为对象数组，两端（GUI / CLI）从此同形：消费方可以按
  `code` 统计或抑制某类提示，不必匹配翻译后的句子；`text` 是给人读的回退。
- **破坏性**：按字符串读 `limitations` 的脚本需要改读 `limitations[].text`。
  契约见 `docs/contracts/analysis-report-v15.schema.json`，校验器会拒绝未声明的键。

### 自定义规则文件导入 / 导出

- 「自定义规则」卡片新增导入与导出：导出把当前配置写成 `appinfotool.custom-rules.v1`，
  导入按 id 合并（同 id 替换、新 id 追加），可分享与提交。
- 导入是**部分成功**：坏规则逐条跳过并在对话框里列出「第几项、为什么」；
  未知 `kind` 直接跳过而不是猜成 glob。整份文件不是 JSON 才整体失败。
- SBOM 组件级差异（V3 F05 收尾）：报告 schema v14 写入归一化组件（id/name/version/purl），历史对比新增「组件」分组，版本变化记为 modified；`docs/contracts/analysis-report-v14.schema.json`。
- 规则编辑器（V3 F10）：设置页可图形化新增/编辑/删除自定义规则（保存前走同一套校验）；扫描器开关写进扫描配置并在分析时真实跳过，不只是隐藏卡片。
- 离线漏洞情报（V3 F08 首版）：设置 → 安全与诊断可导入 OSV JSON（数组 / `{"vulns":[…]}` / NDJSON），
  分析页「安全」Tab 按 Maven 坐标与版本区间比对；未导入时明确显示「未检查」而不是「无漏洞」，
  不做联网查询、不内置 CVE 库。

- 真实样本门禁接入公开样本：`test/samples/manifest.json` 固定两个 F-Droid 真实
  APK（url + SHA-256），`external-samples` 自动下载校验后真实执行；iOS 侧无公开
  `.ipa`，按平台收窄并在 CI 日志中 warning。
- `sample_regression_test` 现在把安全审计结论传进分析模型，清单里的
  `expectedFindingRules` 断言不再形同虚设。

### 功能补齐（2.11.1 第三阶段）

- **AAB 清单字段**：从 `.aab` 的 proto 清单解析 `uses-permission`、`uses-feature`（必需/可选）、
  四类组件（含 `exported`/`enabled`/权限/authorities/intent-filter）与 `compileSdkVersion`，
  概览与组件/权限面板随之可用；签名与库识别仍按 AAB 语义隐藏。
- **IPA 安装页元数据**：文件条显示应用名、版本、Bundle ID 与 Build（只读 `Info.plist`，
  解析失败退回文件名，不阻塞选包）。
- **ja / ko 语言包补齐**：六语言键集完全一致（ja/ko 各补 146 键），并把 CI 断言从
  「四个分组」升级为「全量键集一致 + 无英文复制 + 占位符一致」。
- **对比页 DEX 行**：字段差异表新增 `android.dexCount`（未读结构时显示「未读取」，不写 0）。

### 发布流程

- 删除 `.github/allow-no-samples`：2.11.0 的文件式豁免不再适用，后续 tag
  在未配置真实样本时会直接失败，而不是继续沿用旧豁免。
- `feature/2.11.0` 已合并回 `main`，主分支与 `v2.11.0` 内容一致；`v2.11.0`
  tag 与 Release 未移动。
- fork 仓库的 Homebrew / Scoop 发布限制已写入 README（两个 job 带上游仓库守卫）。


> **真实样本未验证**（2.11.0）：该次发布由仓库内 `.github/allow-no-samples` 显式豁免，
> 单元测试与各平台构建通过，但没有跑真实 APK/IPA 端到端样本测试。
> 该文件已在 2.11.1 开发周期删除；具体见下方 Unreleased。

## 2.11.0 — 2026-11-28

这一版把「概览信息、权限说明、签名信息、库识别」四块补齐，并把主导航按 V4 原型重做。
数据全部随包内置，解析与展示仍然离线完成。

### 权限说明与风险

此前权限只有一行名字列表。现在每条 `uses-permission` 都能给出官方标题与说明，
并按平台保护级别（危险 / 签名 / 签名或系统 / 内部 / 普通）和风险分组展示：

- 内置 `assets/data/android/protection.json`：Android 37.0 的 1102 条 `protectionLevel`
  位掩码，解析出基础级别与 24 个标志位（privileged、runtime、appop…）。
- 风险分组是**工具策略**而非恶意判定：16 个显式高危 + 6 个敏感特殊权限，
  其余按 dangerous / normal / system 归类，界面上固定写明「不等于恶意」。
- 官方标题与说明跟随界面语言，缺失时回退英文短名，不伪造文案。

### iOS 安装（.ipa）

安装页现在接受 `.ipa`：选择后设备区换成 iOS 设备卡，通过 libimobiledevice 的
`idevice_id` 枚举设备、`ideviceinstaller -i` 安装，输出进同一个日志控制台。
工具缺失时显示 `brew install libimobiledevice ideviceinstaller` 指引。

### 报告补证书字段（schema v11）

导出的 JSON 里现在有 `signatureSummary.certificates`：每张证书的
平台、签名方案、主体、签发者、序列号、有效期、签名算法、公钥算法与长度、
以及 SHA-256 / SHA-1 / MD5 三种指纹。此前这些只在界面上，归档后无法复现。

- `null` 表示**没采集**（例如 XAPK 没做签名分析），空数组表示**采集过、
  一个证书都没有** —— 两种语义必须分开。
- Markdown 的签名小节本来就渲染证书详情，这次把 JSON 对齐到同一份事实。

### AAB 与分包

- **AAB 解析**：`.aab` 现在可以打开 —— 手写 protobuf + proto XML + `resources.pb`，
  纯 Dart、无新依赖。可读出包名、版本、min/target SDK、多语言标签、图标、
  DEX 与原生库条目、结构统计；AAB 没有安装语义，因此不显示签名与库识别区块。
- **分包解析去 aapt2 化**：XAPK / APKM / APKS 的标签、图标、组件、ABI 改为
  **内置解析器优先**，`aapt2` 退居兜底 —— 没装 Android SDK 的机器上也能完整
  显示分包信息。

### 库识别

- **离线导入规则包**：设置 → 安全与诊断 →「库识别规则」可直接选择上游
  `portable-v5.zip`，校验 schema 后落盘并立即生效；坏包给出错误码并保留原规则，
  可一键恢复内置。规则更新不再需要重新发版。（LibChecker）

按 LibChecker-Rules（Apache-2.0，`dataVersion 50`）做 SDK 识别，规则随包内置：

- 原生库按 `.so` 文件名匹配并按 ABI 合并、体积求和；加固壳做交叉验证
  （`libjiagu*` 需要 `com.qihoo.*` / `com.tianyu.*` 证据，`libapp.so` 需要 Flutter 证据）。
- 组件按类名或 Intent action 匹配，DEX 按包名前缀匹配并支持上游 82 条正则规则。
- 识别 Kotlin、Jetpack Compose、Flutter、Unity 与商业壳；197 个厂商图标经
  `flutter_svg` 渲染，缺失时退回字母牌。
- 未识别的原生库按体积单列；规则更新用 `tool/sync_libchecker_rules.py` 重新生成资产。

### 签名信息

签名页从「一段 text」改成证书面板，不再依赖 apksigner 才能看到细节：

- 读取 v1 `META-INF/*.RSA`（PKCS#7）与 v2 / v3 / v3.1 APK Signing Block 的全部签名者与证书。
- 每张证书给出主题与签发者 DN、序列号、有效期、公钥算法（RSA 位数 / EC 曲线）、
  签名算法，以及 SHA-256 / SHA-1 / MD5 三种指纹（冒号大写、可复制）。
- 证书是**本地读取，不等于验证通过**：验证仍由 apksigner 完成，缺失时显示「未验证」。

### 概览与清单

- 硬件/软件特性（必需与可选）、语言列表（标签 + 本地化名称 + 自称）、启动 Activity、
  Application 类、编译 SDK、SDK 系统发布年月。
- 组件改为按类型分组的独立面板：每个组件显示导出状态、默认导出、权限、
  authorities 与 Intent action，不再被截断成 8 行文本。
- 屏幕密度显示为 ldpi…xxxhdpi，语言显示为「语言（地区）· 自称」。

### 界面（V4 原型）

- 侧边栏、顶栏、概览、分析、对比、安装、设置按 `docs/prototypes/ui-redesign-v4` 重做：
  概览 hero 与 POSTURE 卡等高、最近文件与会话日志等高、最近文件显示真实应用图标。
- 分析页右栏顶部对齐、硬件与软件特性卡移入右栏底部、库识别显示厂商 LOGO、
  权限保护级别中文化，解析完成后默认回到「概览」Tab。
- 全局卡片间距统一为 12，修掉相邻卡片共用一条边框的问题。
- 安装页补齐设备 ABI / 可用空间、adb 版本、`-g` 选项与持久化安装历史。
- 对比页的短标签全部进语言包（此前英文界面会显示中文常量）。

### 国际化

六语言（en / ja / ko / zh-CN / zh-HK / zh-TW）补齐本轮所有新文案，
包括主题名、保护级别、库识别、签名、安装与设置行；每语言 1630 个键。

### 报告（schema v10）

- 导出的 Markdown / JSON / HTML 现在包含**权限分级表**（风险、protectionLevel、
  原始位掩码与标志位）与**库识别**小节（SDK 分组、未识别原生库、Kotlin/Compose）。
- 两者都是可选块：采集失败或未传安装包路径时整个键不出现，不会用空数组
  把「没跑」写成「没有」。权限说明与库识别需要重新读 DEX，因此导出时才会计算。

### 测试

- 根 1,957 通过 / 20 跳过（跳过项需 `APPINFOTOOL_SAMPLES`）；五包测试与 `flutter analyze` 零问题。
- 新增测试：权限面板、签名面板（含真实夹具证书的 11 个字段）、LibChecker 引擎
  （25 + 14）、库面板端到端、组件面板、卡片间距、缓存管理、安装历史、V4 对比页、X.509 解析。

---

## 2.10.6 — 2026-11-26

这一版只做一件事：让排查 Windows 慢不再依赖手动翻日志。

### 一键复制诊断信息

设置 → 调试 新增「复制诊断信息」。它先把日志缓冲落盘，再从 `debug.log` 里
只挑带时间戳的 `[PERF]` 行与解析起点，并在头部写明应用版本、平台与日志
修改时间 —— 旧日志一眼可辨，不会再把几周前的记录当成刚测的结果。

此前用户多次发来的是同一份 10-23～11-02 的旧日志（连截断位置都一样），
既没有 `worker=[...]` 分段，也无法判断 2.10.4 的重复解析闸门是否生效。
这个按钮把「找对文件、找对行」从用户手里挪到应用里。

### 测试

- 根 1,843 通过 / 16 跳过；五包 677 通过；analyze 与 format 零问题。
- 新增 `test/diagnostics_report_test.dart`：只保留相关行、空日志、条数上限、CRLF。

---

## 2.10.5 — 2026-11-26

这一版不碰解析算法，修的是**让你拿得到诊断数据**的那条链路。

### 调试日志开关会永久停写

`Config.loadConfig()` 在启动时注册 `onRecord` 监听；设置页切换「调试日志」
走 `dispose()` → `init()`，而旧的 `init()` 只打开文件、**不重新订阅**。
用户在设置里打开开关之后，`debug.log` 从此不再写入 —— 2.10.3 加的分段计时
确实打了，只是日志没落盘，于是「Windows 慢」只能继续靠猜。

现在 `init()` / `initLogger()` 共用 `_ensureListening()`，重复调用不会重复订阅。
另外「打开调试目录」此前误传文件路径、与「打开调试日志」按钮行为相同，
改为传父目录，轮换文件 `debug.log.1` 也能翻到。

### 发布正文的下载命令不再写死旧版本

`docs/release-install-notes.md` 的 curl / PowerShell 示例从 `V=1.1.0` 起就写死
版本号，到 2.10.4 仍是 `V=2.9.0`；CI 只替换 `{版本}` 占位符，写死的数字
抓不到 —— 每个 Release 的「命令行下载」都在教用户装回旧版。现改为占位符，
并在发布正文组装步骤加了替换前守卫：写死版本号直接 fail CI。

**已发布的 v2.10.4 正文不会回填**，需要新版本请直接点 Release assets。

### 测试

- 根 1,839 通过 / 16 跳过；五包 677 通过；analyze 与 format 零问题。
- 新增 `test/logger_reinit_test.dart`：开关后仍写入、重复初始化不重复订阅、
  关闭后级别回到 INFO。

---

## 2.10.4 — 2026-11-26

这一版修一个**把解析成本翻倍**的编排缺陷，并补上排查「Windows 慢」所需的
最后一段计时。

### 同一个包被并行解析两遍

双击一个包启动应用时，路径会从**两条入口**同时到达分析页：命令行参数与
文件关联事件（`fileOpened`）。两者都调 `loadApkInfo`，于是同一个包被并行
解析两遍，两份都跑到完成，前一份的结果随后被代际号丢弃。

Windows 实测日志（v2.10.2，75 MB 的包）：

```
16:34:50.976 getApkInfo: apk=[...] start
16:34:51.171 getApkInfo: apk=[...] start
16:35:10.705 [PERF] ... total=19728ms
16:35:11.014 [PERF] ... total=19842ms
```

现在同一个文件在解析中时，第二次触发直接复用那一次的结果
（`ParseRequestGate`）。同时补上「换文件时提前取消上一次仍在跑的任务」——
此前旧任务要等**自己跑完**才在 `finally` 里被取消，那时已经白跑整个解析。

### 哈希线也有计时了

`computeFileHashes` 会打一行 `[PERF] computeFileHashes: …ms (3 isolates,
file read 3×)`。它是唯一与解析**并行**、会抢 IO 与核的环节，此前日志里
完全看不见 —— 「解析慢是不是被哈希拖的」只能靠猜。

### 测试

- 根 1,836 通过 / 16 跳过；五包 677 通过；analyze 与 format 零问题。
- 新增 `test/parse_request_gate_test.dart`：重复触发被拦、结束后可重开、
  **旧请求的 `finish` 不会清掉新请求的占用**（这类闸门最典型的错法）。

---

## 2.10.3 — 2026-11-26

这一版压**打开一个包的等待时间**，重点在 Windows：那里进程启动、`PATH` 探测
与文件 IO 都比 macOS 贵一个量级，而此前的实现把这些成本乘了十几倍。

### 三段独立扫描并行

`ApkParseTask` 的 worker 里，以下三段本来串行、彼此又完全不依赖：

- DEX 方法扫描（加载链与审计共用）；
- DEX 字符串线索扫描（`audit` 内部原本自己再算一遍）；
- v2/v3 内容摘要（整包 SHA-256）。

现在它们在三个 isolate 里并行跑，结果再一起交给审计。`audit()` 新增
`clueScan` 参数复用已算好的字符串扫描 —— **同一份 DEX 不再扫两遍**。

- 68.8 MB / 2 个 DEX 的样本上，这三段串行约 1.7 s；并行后是其中最慢一段
  的耗时。
- 9.2 MB 样本实测端到端 **374 → 335 ms**（`audit` 从 70 降到 51 ms）。
- **核数 < 3 或 DEX 总量 < 4 MiB 时自动退回串行**：子 isolate 要各复制一份
  DEX 字节，小包上那笔开销换不回收益（实测小包净收益只有 40 ms）。
- 代价：峰值 RSS 上升约一份 DEX 的体量；取消时子 isolate 不会被连带杀掉，
  会把自己那段扫完（受扫描预算约束）才退出。

### 工具路径不再重复扫盘

`CommandTools` 的 `findAapt2Path` / `findApkSignerPath` / `findAdbPath` 此前
**每次调用**都会走一遍 `PATH` × `PATHEXT` 的同步 `File.existsSync`，而
`ApkInfo.renderIcon` 是**为每个图标候选调一次**。现在按
「工具名 + 三个设置项 + 数据目录」缓存，设置变更自然失效；下载工具后由
`downloadDependencies` 显式调用 `invalidateCache()`。

- `builtin` 档且内置工具确实存在时，不再探测系统环境 —— 那一档的结论本来
  就是内置路径，探测纯属白付一次全盘 stat。
- Windows 上 `PATH` 里只要有一条连不通的网络路径，单次探测就可能卡数秒；
  这条路径现在从「每个图标候选一次」变成「每次解析最多一次」。

### 可诊断性

`ParsedApkData` 新增 `stageTimings`，worker 回传
`open / parse / dex / resources / facts / scan / native / audit` 各段耗时，
主 isolate 打成一行：

```
[PERF] getApkInfo(builtin): total=335ms | icon=23ms | worker=259ms
  [open=18 parse=38 dex=47 resources=11 facts=6 scan=85 parallelIsolates=1 native=2 audit=51]
  | spawn+transfer=53ms
```

此前 builtin 路径只有 `total` 与 `icon` 两个数，分不清慢在解压、DEX 扫描
还是封签 —— 「Windows 上很慢」只能靠猜。现在打开设置里的「调试日志」再解析
一个包，日志里就有可对照的分布。

新增 `tool/perf_probe_getapk_test.dart`：测的是**用户实际等待**（`getApkInfo`
全链路 + 三条并行线），与既有的 `perf_probe_apk_test.dart`（worker 内部分段）
互补。

### 修掉一个跨 isolate 的隐患

`Isolate.run` 的闭包会连同**所在作用域**一起被发送。worker 的作用域里有
`ApkReader`（持归档与文件句柄），内联闭包写法会抛
「Illegal argument in isolate message」。并行段因此改为顶层函数，作用域里
只有参数 —— 这个问题是在 `perf_probe_apk_test.dart` 里真实踩到的，
生产代码当时只是恰好没被共享上下文波及。

### 测试

- 根 1,832 通过 / 16 跳过；五包 677 通过；analyze 与 format 零问题。
- 新增：`clueScan` 传入与内部自算**逐条结论一致**、传入值真的被采用；
  工具路径缓存的命中/失效/设置变更。

---

## 2.10.2 — 2026-11-25

这一版修**安全检测报告的可信度缺口**：12 条说明 code 没有在呈现层注册（中文
界面显示英文原文或机器 id），以及规则 F 的否定结论超出了实际扫描范围。

### 覆盖维度与说明

- `android.dex.unicodeStrings` 补上维度名 —— 此前 6 种语言的界面与 Markdown
  都直接显示 `android.dex.unicodeStrings` 这个机器标识。
- Android 的 4 条 Unicode 覆盖说明（`no_content` / `untrusted` / `truncated` /
  `scope`）补上本地化；iOS 同名 3 条早已注册，属于两平台不对称漏接。
- `android.dex.dynamic_loading` 补上 case ——「运行时加载的 DEX 不在本次分析
  范围」这条最关键的警告，此前在 6 种语言里都是英文。
- 守卫第一次跑又抓出 **6 条同类遗漏**：`android.sdk_inventory.*`、
  `android.native_hardening.*`、`ios.entitlements.*` 的覆盖说明只注册在
  「局限说明」通道，覆盖网格里一直是英文。文案复用 `security.limitation_notes`，
  不再复制一份（两条通道说的是同一件事，复制只会让措辞漂移）。

### 守卫

- 新增 `test/coverage_note_registration_test.dart`：从引擎源码提取全部 code，
  用哨兵字符串断言呈现层没有回退英文；zh-CN 还要求不等于英文原文（只复制
  英文也算没翻译）。
- 两个既有测试里写死的 **16 个维度清单**改为从源码提取（实际 23 个）。写死
  清单正是上一轮漏检的原因：新增维度漏文案时守卫全绿。
- 覆盖说明清单同样从写死的 24 条改为动态提取（实际 38 条）。

### 规则 F：否定结论不再超出实际扫描范围（Android + iOS）

- `ANDROID-RULE-F` / `IOS-RULE-F`（「本次未发现上传特征」）此前只要读到
  DEX / 可执行字节就给 `confidence: confirmed`。加固包单个文件超过扫描预算、
  只扫到前一段时，报告仍说「未发现」—— 读者会理解成「这个应用不上传」。
- 现在按实际覆盖判定完整性：Android 看 `scan.skippedForBudget` /
  `methodScan.truncatedForBudget` / `methodScan.notTraversable`；iOS 看
  单文件超预算与「嵌套二进制根本没读到」。不完整时置信度降为 `unknown`，
  正文换成 `*_rule_f_truncated` 并写明「扫了 X / Y 字节（Z%），N 个超出预算」。
- 证据（`rule_f.scope`）也带上字节数与比例 —— 完整扫描时同样显示，读者能
  直接看到这条否定结论的底数。iOS 这条证据此前**完全没有本地化**（纯英文），
  现在与 Android 同构。
- 不完整时**仍然产出这一条**：不产出会留下空列表，正是规则 F 要避免的
  「没查」与「没有」分不清。

### 清理

- `android.split_apk.base_only` 已无生产者，删除 switch case、6 个语言包的键
  与测试引用。
- `_auditExtractedBaseApk` 的注释不再声称「仅覆盖 base APK」：split 的 DEX、
  原生库、资源字符串、证书与密封都参与分析，只有清单与资源表取自 base。

### 测试

- 根 1,827 通过 / 16 跳过；五包 677 通过；analyze 与 format 零问题。

## 2.10.1 — 2026-11-19

这一版修**批量重命名**，并砍掉解析流程里一段无谓的解压。

### 批量重命名

- **iOS 包不再「假成功」**：此前逐个走 `getApkInfo`，而它不认 `.ipa` ——
  IPA 拿不到应用名，退回文件名后新旧名字相同，界面报「已重命名 N 个」
  而磁盘上什么都没变。现在 `.ipa` 读 `Payload/*.app/Info.plist`
  （`CFBundleDisplayName` / `CFBundleShortVersionString`），
  `.xapk` / `.apkm` / `.apks` 读容器自带的 `manifest.json`。
- **不再为改名跑完整解析**：原来每个文件都要跑资源表 + DEX 方法扫描 +
  原生库符号 + 载荷探测 + 图标渲染 + 安全审计。现在只读「名字 + 版本」，
  且跑在独立 isolate 里；对话框显示「正在读取 3/12」而不是干等。
- **不覆盖磁盘上已有的同名文件**：POSIX 的 `rename(2)` 会静默覆盖目标，
  所以先判一次，占用时自动追加 ` (2)`、` (3)`。此前既不判磁盘，
  也不判目录 —— 不同目录的同名文件会被迫改名，而目标已存在时又会被覆盖。
- **两阶段改名**：同一批里名字互换（A→B、B→A）时，逐个直接改名会把还没
  搬走的那个覆盖掉。检测到交叉后先改成临时名再改成最终名，失败时回滚。
- **失败要说清原因**：区分「源文件已不存在」「目标名已被占用」「写入失败」，
  并在对话框里逐条列出，而不是只报一句「N 个文件失败」。
- `xxx.apk.1` 这类下载后缀整体保留，不再被截成 `.1`。

### 解析速度

- **载荷探测改为有界前缀读**：`_probePayloads` 只看条目开头 4 KiB，
  却用 `readFile` 把整条解压出来。64 条 8 MiB 的 `assets/` 资源包因此
  白解压 436 MB —— 实测同一批条目 **159 ms → 2 ms**，峰值内存从
  「一条条目」降到 64 KiB。`HardeningScanner` 早在 2.4.12 就改成了
  有界前缀读（343 MB 的包 30 ms → 896 ms 的那个坑），这条路径此前漏了。
- 新增 `ApkReader.readFilePrefix`，与 `readFile` 共用同一个读取预算。

### 已知限制

- 改名之后「最近文件」与当前打开的文件仍指向旧路径；重命名不改文件内容。
- 批量模式**不逐个弹保存面板**：就地改名失败即记为失败（macOS 沙箱下
  会 EPERM，本应用未开沙箱）。

## 2.10.0 — 2026-11-11

这一版把**安全检测结论**接进了版本对比：差异页与差异报告从此能回答
「新版本多了哪些风险」，而不只是「文件里写了什么」。

### 新增：对比里的安全检测

- 五个维度：最高风险等级、发现条数、五段链等级、命中的规则集合、覆盖缺口集合。
- 差异页、Markdown、JSON 三端同源（同一份 `PackageDiff`）；JSON 结构未变，
  新维度以 `security.*` 的 id 出现在 `fields[]` / `sets[]` 里。
- **没做审计记 `notRequested` 并带原因**，而不是「不产出」—— 后者会把另一侧的
  发现整片算成「删除」，读起来像「新版本修好了这些漏洞」。
- 集合成员按规则级身份：同一规则多命中只算一条，次数变化看「发现条数」字段。
- 空覆盖表记 `unsupported`（本引擎没产出结构化覆盖），不是「没有缺口」；
  `notApplicable` 不计入缺口。

### 修复

- 差异报告末尾的范围声明原本写着「发现项差异不在范围内」，与实现矛盾。
  六种语言同步改为「按规则级对比 / 次数看字段 / 不对比运行时行为」。
- 五段链等级文案收敛到 `DetailRenderer.cryptoTheftLevelLabel`，详情页与差异页
  共用一份映射（此前 `knownFamily` 与 `strongEvidence` 共用一句话这类细节
  只存在于卡片里，另写一份必然漂移）。

### 已知限制

- 同一规则的**严重度变化**不单独呈现：集合只回答「在不在」，最高等级字段只
  回答「最高那条」。逐规则比等级需要另一层设计。
- 对比的两侧都只有静态证据，运行时行为不在范围内。
- ja / ko 的 `field_diagnostic` 组此前整体缺失（回退英文），本次只补了安全
  相关的 3 个键。

## 2.9.0 — 2026-11-05

这一版把「盗 U」检测从单点字符串命中推进到**静态证据链**，同时补了 Unicode
覆盖、分包审计、基线/密封和一批安装与关联修复。

### 新增：盗 U 静态证据

- 五段链 `capability → source → injection → payload → family`，每段带
  `ruleIds`；JSON schema 升到 v8，Markdown/JSON/界面共用同一份事实。
- APK 密封：v1 MANIFEST、v2/v3 内容摘要；iOS CodeResources v1/v2。
- 官方基线：Android 证书 / iOS Team ID 匹配，支持 `match/mismatch/noBaseline/
  unavailable`；基线文件带 SHA-256 完整性校验。
- 中文话术：Android DEX MUTF-8、`resources.arsc`、文本 assets；iOS Mach-O
  UTF-8/UTF-16、`.strings` / 本地化文件。
- Split / XAPK：split DEX、资源字符串、原生库、制品清单、加载链、载荷探测和
  密封校验纳入审计。
- 内存/性能：IPA 安全审计约 5.8 s → 2.2 s；但峰值内存仍约 526–546 MB，
  这是本版已知限制。

### 风险呈现

- 密封不一致、基线不一致产出 P1 事实级 finding，不做「恶意」判决。
- 所有话术命中仍是 info 元线索；没有运行时/网络证据，不声称检出率。
- `signatureVerified` 仍恒为 false（仅内容摘要，不做密码学验签）。

### 修复

- 修正原审计 6 条 P1：缩略图 HKCU/HKLM、adb 缺失提示、XAPK 元数据回退、
  语言选择器 6 项、Markdown 字段、macOS 12 要求。
- Windows 缩略图：安装器改 HKCU，状态同时读 HKLM，旧机器级注册显示警告并
  尝试管理员清理。
- 文件关联：启动时只登记候选，不再替用户写默认打开方式。
- 安装失败：`INSTALL_FAILED_*` 映射为本地化文案，覆盖单 APK、XAPK/APKS。
- APKS：解析 `toc.pb`，优先使用 bundletool 的分包清单。
- 损坏 manifest：从 `resources.arsc` 回退包名并继续审计，界面显示“部分解析”。
- 批量重命名：按应用名/应用名-版本多选重命名。
- iOS 分发类型：App Store / Ad Hoc / Enterprise / Development / unknown。
- 修正 iOS CodeResources 超过 64 条时把“已验部分”误标成 `notChecked`；现在保留
  `verified` + `checked/total` + `entry_limit`，摘要函数不可用才标 `notChecked`。
- 主应用根目录下的独立 `.dylib` 纳入安全扫描目标（此前只报 `IOS-REPACKAGED`，
  不分析其 Mach-O/字符串/选择子）。
- Android v1 MANIFEST 与 iOS CodeResources 采用同一部分覆盖语义：只有一条都
  未验成才标 `notChecked`；已验部分保留 `verified` + `checked/total`。

### 2026-11-06 追加修复

- 加固 APK：AXML 字符串池前被塞入 78 个诱饵 chunk（真实偏移 0x10268）时，
  按 AOSP / aapt2 的口径跳过未知 chunk 再定位字符串池，版本、权限、组件与
  label 不再退化成「只有包名」。跳过的数量与偏移写进覆盖说明；逐块先验边界，
  并有 256 块 / 8 MiB 上限。两条 AXML 解码入口（清单、矢量图/自适应图标）同时生效。
- Windows 安装器冒烟：从卸载键解析实际安装目录、去掉不稳定的自动冒烟改走手动脚本；
  带连字符的 tag 正确标记为 prerelease。
- 期望值用 `aapt2 dump badging` 独立核对：31 条权限逐条一致。

### 已知限制

- 官方基线只有 2 条 Android，iOS 为 0 条；没有官方样本，不能据此判断官方性。
- IPA 峰值内存约 526–546 MB；真实大包性能未压测。
- iOS CodeResources 最多 64 条 / 64 MiB；大包会 `notChecked`。
- 真实样本 E2E 在 CI 仍因无样本跳过。
- C-4 维持“不拆 10 张重复 finding”，规则 id 挂在 `chain[].ruleIds`。

## 2.8.7 — 2026-10-22

这一版全部来自对一个 Android 包和一个 iOS 包**导出的报告逐行核对**。四个 bug、
六项质量问题，其中一条会让**已有报告的部分结论发生变化** —— 先说那一条。

### ⚠️ 十个包的「有照片选择器」是误判

`IOS-PHOTO-PICKER` 此前把 `PhotosUI` 这个**框架引用**当成证据。但那个字面量
出现在每个链接了 PhotosUI 的二进制里：

```
/System/Library/Frameworks/PhotosUI.framework/PhotosUI
```

于是「链接了 PhotosUI」被读成「用了照片选择器」—— 任何带相册功能的应用都会命中。

**去掉这条弱证据后，12 个真实 IPA 里只有 2 个真的有 `PHPickerViewController`。**
更麻烦的是：另外 10 个因为这条假阳性，「有选择器」成立，于是
`IOS-RULE-A`（广泛相册访问但**没有**选择器路径）**不成立** ——
一个更严重的问题被盖住了。

拿 `皇冠-v6.9.63.ipa` 逐条验证过：它确实只有 `PHPhotoLibrary` + `PHAsset`，
没有 `PHPickerViewController`。新结论 `IOS-RULE-A [p2]` 是对的。

**所以：如果你之前用旧版本分析过 iOS 包、结论里写着「发现系统照片选择器」，
重新分析一次。** 这条同时会让一部分包的 `IOS-RULE-A` 出现 —— 不是新增了问题，
是之前被遮住了。

### 三个纯 bug

| bug | 现象 |
|---|---|
| `'$entry.key'` 在 Dart 里只插值 `entry` | 17 条用途说明的证据位置印成 `MapEntry(NSAppleMusicUsageDescription: …).key`。`.key` 是字面量，要写 `${entry.key}` |
| 短 TLD 截断长标签 | `com.apple.coremedia` → `com.apple.co`、`io.agora.media` → `io.agora.me`。一个真实 IPA 的域名清单里约 **1/4** 是这种碎片 |
| 否定结论被算成「能力」 | 能力视图里出现 `数据外发 \| 1 \| ANDROID-RULE-F` —— 而 RULE-F 说的是「**未发现**上传特征」 |

域名那条的修法是给 TLD 加一个 `(?![a-z0-9])` 边界断言：短 TLD（`co`/`me`/`io`）
会在长标签里提前收工，必须要求它后面是一个标签边界。

### 结论段：不再只写两行

此前 `## 结论` 只有「签名 + Android 加固」，**完全没有 iOS 分支**。于是一个
被注入 `kKipwwl.dylib`、描述文件还属于**另一个应用**的包，结论段只写：

```
- 签名信息: 签名验证失败
```

现在按这个顺序：

1. 签名结论
2. **描述文件授权的是另一个应用**（比签名失败更硬 —— 重签/重打包已经是结论）
3. **按等级排序的前 3 条发现**，超出部分写「另有 N 条」
4. Android 加固线索

元信息与否定结论（`ANDROID-RULE-F`、`IOS-SCAN-COVERAGE`）不进这一段 ——
结论段只说「发现了什么」。

### 其余六项

- **组件不再渲染两遍**：表格里只写「18 个（见下方列表）」，此前用 `<br>` 拼进
  单元格再列一遍，一份 274 行的报告里约 40 行是纯重复。
- **中英混排**：`declared; no matching API marker found in the scanned DEX`
  这类英文硬编码接上了本地化。
- **`READ_PRIVILEGED_PHONE_STATE` 编目**：此前落在「未编目」的汇总桶，只写
  「另有 3 项权限未纳入风险目录」—— 读者会以为它可能有实际能力。它是
  signature 级，第三方应用拿不到，现在会明说「这条声明不会生效」。
- **`ios.machoSites` 的覆盖措辞**：补「这一维只覆盖扫描过的可执行文件」——
  「24490/24490 已覆盖」读起来像「全看了」，其实只在 20/69 个文件之内。
- 规则库版本升到 `android-permissions-2026.10.3`。
- 空「解析诊断」一节本来就不渲染表头（我核对时曾误判，已更正评审文档）。

### 质量

- 新增 `test/report_conclusion_test.dart`（8 条）：结论段按等级排序、元信息不进
  结论、授权不匹配进结论、能力视图排除元信息。
- 新增域名边界测试（7 条）：短 TLD 不截断、真域名照常提取。
- 权限目录的守卫测试抓到了新编目权限缺文案，已补齐 6 种语言。
- 门禁：根 **1,746** + 包内 93/144/25/40/145 全绿；语料基线已重新生成并验证。

## 2.8.6 — 2026-10-22

修一个会让整个窗口黑屏的 bug，并给同类问题加上回归测试。

### 无线配对的「取消」关不掉对话框

点「无线配对」再点「取消」，对话框不消失，整个窗口只剩黑底 + 那个对话框
（连左侧导航都没了）。

根因是**类型不匹配**：上一版把配对对话框的返回值从 `bool` 改成「配对成功的 IP」
（`showDialog<String>`），但「取消」按钮还留着 `pop(false)`。

`Navigator.pop` 在关闭路由时会对结果做类型检查（`result as String?`），
`false` 直接抛 `TypeError` —— **对话框根本没关掉**。异常又把这一帧的绘制
打断，所以看到的是「对话框还在、下层全黑」。

改成 `pop()`（不带值，返回 `null`），符合 `String?`。

**这个 bug 已经跟着 2.8.3 / 2.8.4 / 2.8.5 发出去过** —— 是我在改返回值类型时
漏掉了同一个对话框里的另一个出口。

### 扫了一遍同类问题

`showDialog<T>` 与 `pop(value)` 的类型不匹配是**静默**的：编译通过，
只有真的点那个按钮才会抛异常。全仓扫了一遍，另外两处可疑点都是误报
（`showDialog<bool>` 配 `pop(true/false)`、`showDialog<String>` 配 `Map<String,_>`
的 key），只有配对对话框这一处是真的。

### 回归测试

新增两条：打开「无线配对」/「无线连接」→ 点取消 → 断言对话框消失、
页面内容仍在、无异常。**这两条用例在修复前会失败**（配对那条断言
`AlertDialog` 已消失时找到了 1 个）。

### 质量

门禁：根 1,738 + 包内 87/144/25/40/145 = **2,179 条全绿**。

## 2.8.5 — 2026-10-22

修一个把用户带偏的错误提示，外加无线配对一侧的对齐。

### `No route to host` 不再被翻译成「网络问题」

用户报：`192.168.1.35:43931` 连不上，界面提示「端口多半不对，或不在同一网络」。

实测推翻了这句话：

| 检查 | 结果 |
|---|---|
| 本机 / 手机 IP | `192.168.1.34` / `.35` —— 同一网段 |
| `ping 192.168.1.35` | 通，0% 丢包 |
| `nc -vz 192.168.1.35 43931` | **succeeded** —— 端口开着 |
| `adb connect 192.168.1.35:43931` | **No route to host** |
| `adb kill-server` 之后重连 | **立刻成功** |

根因是 **adb 后台进程（server）状态坏了**，而它给出的错误和「端口不对 / 不在
同一网络」是同一句话 —— 用户照着提示改端口只会越改越远。

现在 `AdbService.connect` 失败时会**先用一次 TCP 探测把两者分开**：

- 端口连不上 → 原文就是对的（端口 / 网络问题），不改；
- 端口能连上 → 是 adb 后台的问题，自动 `kill-server` + `start-server` **重试一次**。

重启是无损的（只影响 adb 自己的后台进程，1–2 秒）。重启后仍失败时提示换成
「这台电脑能连上那个端口，但 adb 仍然连不上（已自动重启过后台进程）——
通常是配对失效了」，而不是继续让用户怀疑端口。

### 无线配对：错误也翻译了

配对失败此前直接把 adb 的英文甩出来，现在四种情况各给一句人话：

| adb 原文 | 提示 |
|---|---|
| `Invalid code` / `Wrong password` | 配对码不对（或已过期）—— 重开一次配对弹窗，码会变 |
| `protocol fault …` | 这个端口不响应配对 —— 你多半填了**连接端口** |
| `already paired` | 已经配对过，直接点「无线连接」 |
| `unable to connect` / 超时 | 连不上配对端口 —— 确认手机还停在配对弹窗上 |

其中 `protocol fault` 那条是实测出来的：拿连接端口去 `adb pair` 就是这个输出。

顺带把 `parsePairResult` 改成**文本优先、不看退出码**，与 `parseConnectResult`
同一口径 —— 各版本 adb 对「成功」的退出码并不统一，而成功时一定会打印
`Successfully paired to …`。

### 质量

- 新增测试：`probeTcp` 三条（监听中 / 没人监听 / 主机不可解析）、
  配对失败的两种真实形状（`protocol fault`、退出码非零但文本是成功）。
- 门禁：根 1,736 + 包内 87/144/25/40/145 = **2,177 条全绿**。

## 2.8.4 — 2026-10-22

安全检测这一版做了七件事，其中最大的一件是 **iOS 补上了「调用点」这一层证据** ——
在此之前，iOS 只能回答「这个 API 出现在二进制里」，Android 却能回答「它在哪个函数里」。

### iOS：调用点归属

Android 有 DEX 的 `code_item`，指令是结构化的；iOS 没有，所以这一层一直是空的。
现在补上了，做法是不做完整反汇编，只解三样东西：

| 步 | 做法 |
|---|---|
| 1 | 解 `__objc_selrefs` / `__objc_classrefs` 的 8 字节指针表 |
| 2 | 扫 `__text` 找 `ADRP` + `ADD`/`LDR` 指令对，算出它访问的是哪个槽位 |
| 3 | 用 `LC_FUNCTION_STARTS` 二分查找，把指令地址映射到函数 |

两个细节值得说：

- **指针不解析 `LC_DYLD_CHAINED_FIXUPS` 头部**。文件里的指针是重定位前的形态，
  编码随链接器版本而变；与其写几百行去认格式，不如把四种可能的解读都试一遍，
  **以「落进目标节的范围」为判据** —— 一个几十 KB 的区间本身就是很强的校验。
- **`ADRP` 不能要求紧跟使用它的指令**。编译器常把两个 `ADRP` 排在一起再分别用，
  只认相邻两条时召回率只有 29%；改成「按寄存器记住最近一次 `ADRP`」后升到 33%。

类引用还多解了两层：`class_t`（`__objc_data`）→ `class_ro_t` → `__objc_classname`。
实测一个 4.9 MB 的 `__text`：2,815 个选择子槽位 + 344 个类槽位，
**8,795 条引用全部归属到函数，25 ms**。

覆盖率维度 `ios.machoSites` 因此从「恒为 notCovered」变成了真实数字。

### 三条没做成的路，都写进了代码注释

| 尝试 | 结果 |
|---|---|
| 扫 `__objc_classrefs` 直接拿类名 | 槽位指向 **class 对象**，不是名字字符串；后来靠多解两层解决 |
| 扫 `__objc_stubs` 找调用者 | 只多出 **1** 条引用，却让审计从 25 ms 涨到 392 ms（二次扫 `__text`）。这个二进制不走 stubs，回退 |
| 按命中次数截断结果 | 把 `requestAccessForMediaType:` 这种低频选择子全裁了 —— 而它们正是规则要用的。去掉截断 |

**边界写在覆盖率说明里**：`__objc_classrefs` 主要覆盖**应用自己的类**；
`AVCaptureDevice`、`CNContactStore` 这类系统框架类通常通过 `objc_msgSend`
直接调用或 `NSClassFromString` 取得，不在这条路的覆盖范围内。

### 其余六件事

- **iOS 补上传规则**（`IOS-UPLOAD-API`）：只认 `multipart/form-data` 这类上传专用线索，
  不把 `NSURLSession` 算进来（后者每个应用都有，会变成一条恒亮的记录）。
- **签名证书指纹**：没装 `apksigner` 时，签名结论仍是「无法确认」，但现在会给出
  v2/v3 签名块里的证书 SHA-256，可以拿去和开发者公布的比对。与
  `apksigner --print-certs` 的输出逐字节一致（测试里钉住了基准值）。
- **「疑似」结论补验证步骤**：`suspected` 级发现在建议后面追加一段动态验证的做法
  （`adb logcat` / Xcode Devices 面板），而不是让用户拿着「疑似」无从下手。
- **报告加能力视图**：按检测主题聚合，回答「这个应用在哪些方向上被点名最多」。
  只聚合、不加权 —— 把 P2 + P3 + info 折算成一个分数，那个规则没法解释给用户听。
- **语料基线**：12 个真实 IPA 的 `ruleId:severity` 固定下来，规则改动导致结论变化
  必须显式更新基线。样本不进仓库（版权 + 体积），没设 `APPINFOTOOL_SAMPLES` 时跳过。
- **Windows 发布者改成 WONG**：安装包「应用与功能」里的开发者名、以及 exe 的
  `CompanyName`。`AppId` 保持不变 —— 换了会让老用户装出第二份。

### 质量

门禁：根 1,731 + 包内 87/144/25/40/145 = **2,172 条全绿**。

## 2.8.3 — 2026-10-22

安装页从「能用」变成「好用」：装上之后你看到的是应用本身，而不是一个文件名；
连过的设备不用再找一遍 IP；安装过程中发生的事都在日志里。

### 安装包：显示应用信息，不再只有文件名

| 之前 | 现在 |
|---|---|
| `xxx-v6.9.76.apk` + 大小 | 图标 + 应用名 + 包名 + `v6.9.76 (12)` + 大小 |

走的是与分析页**同一条** `getApkInfo` 流水线，没有为「显示个图标」另写一套解析。
实测一个 105 MB 的包 **860 ms** 读完（含图标），所以不需要单独的轻量解析路径。

### 设备：品牌 / 型号 / 系统版本，并记住连过的设备

`adb devices -l` 只给 `model:SM_G9910` 这种代号，用户认不出是哪台机器。现在
一次 `adb shell` 取 `ro.product.brand` / `manufacturer` / `model` /
`ro.build.version.release`，显示成 `samsung SM_G9910` / `R58M12ABCDE · Android 14`。

解析用的是 `B:` / `N:` / `M:` / `S:` 前缀而不是按行号取 —— 部分定制 ROM 删掉了
`ro.product.brand`，按行号会在空值折叠后**把型号当成品牌**显示。

连过的设备会保存下来（上限 8 条）。**只有无线设备值得保存**：USB 插上就在列表里，
而无线要重新输 IP。所以「已保存的无线设备」只列当前没连上的，点「连接」直接
`adb connect`。这次读不到型号时保留上次的，不清空。

### 安装日志

等宽、可选中、自动滚到底。APK 逐行收 `adb install` 的 stdout / stderr（含
exit code）；XAPK 由安装器报阶段（打开容器 → 分包数量 → 解压完成 →
`install-multiple` 结果）。

### 高级选项按这个项目的实际用法重排

- **「覆盖安装」改为默认开**。分析工具反复装同一个包是常态，关着会让第二次安装
  直接 `INSTALL_FAILED_ALREADY_EXISTS`。
- **新增「安装前先卸载」**。签名不一致时 `-r` 必然失败
  （`INSTALL_FAILED_UPDATE_INCOMPATIBLE`），而重打包的包签名几乎一定与已装版本
  不同 —— 这正是本工具的用户最常撞上的一种失败。没有包名时开关灰掉并说明原因。
- 降级 / 测试包保持原样。

### 分析页：两个图标

- 「重新解析」：放大镜 → **刷新**。放大镜是「查找」的语义，而这里做的是把当前
  文件重新走一遍解析流水线。
- 「打开文件」：`file_open`（带折角的文件）→ **`folder_open`**。前者在 20px 下
  和「更多」里的文档图标几乎分不出来。

### 文档

README 中英文都补了「安装到设备（Android）」一节，并写清楚 **iOS 为什么不做**：
门槛不在工具而在签名 —— IPA 必须「为这台设备签过」才装得上，App Store 包与
砸壳包一律装不上。测试数量同步更新为 1,728 + 441。

### 质量

- 新增测试：设备 `getprop` 输出解析（含 brand 缺失、空值、adb 噪音行）、
  历史设备的合并 / 上限 / 容错、设备行渲染出品牌型号系统版本。
- 门禁：根 1,728 + 包内 87/144/25/40/145 = **2,169 条全绿**。

## 2.8.2 — 2026-10-21

安装从「分析页顶栏的一个按钮」变成左侧导航里的**独立页面**，并且补上了
**无线调试** —— 在此之前想无线安装，只能自己开终端敲 `adb pair`。

### 新增：独立的「安装」页

导航顺序变成：概览 / 分析 / **安装** / 对比 / 设置。

安装其实有三段独立的前置动作：**选包、连设备、配无线**。对话框只能承载最后
一段（在已经连好的设备上点确定），所以无线一直没地方放。独立页面之后三件事
在同一个平面上：

```
选包（点选或直接拖入 APK / XAPK / APKS）
  → 连设备（USB 自动出现；无线在这一页配对）
    → 安装（-r 覆盖 / -d 降级 / -t 测试包 + XAPK 分包勾选）
```

不能安装时给**具体原因**（「先选一个安装包」/「至少选中一台设备」），
而不是让按钮灰着不说话。

### 新增：无线调试

| 操作 | 命令 | 说明 |
|---|---|---|
| 无线配对 | `adb pair <addr> <code>` | 手机：设置 → 开发者选项 → 无线调试 → 使用配对码配对设备 |
| 无线连接 | `adb connect <addr>` | 省略端口时用 5555 |
| 断开 | `adb disconnect <addr>` | 无线设备行尾的按钮 |

两个刻意的取舍：

- **配对端口不补默认值**。它是设备随机生成的（屏幕上那个），补一个 5555 只会
  连到不存在的端口上，换回一句误导人的报错。所以配对要求显式填端口，
  只有「连接」才允许省略。
- **设备状态不折成布尔**。`unauthorized`（要在手机上点「允许调试」）与
  `offline`（线松了 / 信号断了）分开显示 —— 这两种的用户动作完全不同，
  混成一句「不可用」等于没说。

### 删除：分析页的安装入口

`_buildActions` 不分平台，打开 `.ipa` 也会显示「安装」，点下去执行的是
`adb install xxx.ipa`，必然失败 —— 用户看到的是「安装失败」，而不是
「iOS 包不能这样装」。现在这个入口连同 `install_dialog.dart` 一起删掉，
同一件事只留一个入口。

### 一个又踩了一次的坑

`InstallPage` 最初在 `initState` 里枚举设备，结果**一次撞挂 10 个既有测试**。
原因是 `AppShell` 用 `IndexedStack` 承载全部页面，**每个子页都会被建起来**，
于是每个「渲染到外壳」的 widget 测试都会拉起一个 adb 子进程；而
`Process.start` 在测试的 fake-async 区里会留下一个永不完成的零延迟 Timer，
撞上 `!timersPending`。

改成 `didChangeDependencies` + `Visibility.of(context)`：只在页面**真正可见**
时才枚举。这还顺带解决了拖放归属 —— 不可见的页面必须把 `DropTarget` 关掉，
因为 `desktop_drop` 是全局扇出的，而 `IndexedStack` 里各页尺寸完全重叠，
否则拖一个 APK 会被两页同时接住。

### 文档

`docs/notes/install-support-eval.md`：iOS 侧安装能力的评估（未实现）。
结论是技术上可行但门槛在签名、工具、设备信任三处；12 个真实 IPA 里
8 个企业签（任意设备可装）、2 个有效 Ad-Hoc、2 个描述文件已过期。
建议 MVP 只做 macOS + 装前体检，重签名明确不做。

### 质量

- 新增测试覆盖：`adb devices -l` 的真实输出解析（含 daemon 噪音行、
  `unauthorized` / `offline` 区分）、`adb connect` 对失败也返回 0 的陷阱、
  地址补全规则、页面生命周期（await 后 `setState` 不得撞已销毁的 State）、
  小窗口不溢出（1100×700 / 760×520）、拖放归属。
- 门禁：根 1,705 + 包内 87/144/25/40/145 = **2,146 条全绿**。

## 2.8.1 — 2026-10-21

三件事：iOS 新增**重打包 / 注入**识别；设置里的「环境」补上两处缺失的依赖；
以及一轮真实样本暴露出来的误报修复。

### 新增：iOS 重打包 / 注入识别（`IOS-REPACKAGED`）

签名验证能说「这个包的签名对不上」，但说不清**为什么** —— 砸壳、改二进制、
被注入，在 `codesign` 的输出上是同一句话。而注入有一个静态可见的痕迹：
**多出来一个文件**。

判据只有一条：**直接躺在 `.app` 根目录下的 `.dylib`**。正常应用把动态库放在
`Frameworks/`（`Frameworks/libswift_Concurrency.dylib`、
`Frameworks/Foo.framework/Foo`），而注入工具把 tweak 直接扔进 bundle 根。

12 个真实 IPA 跑过，分离度是干净的：

| 结果 | 样本 |
|---|---|
| 命中（7） | `Ptv_signed`（`axexUb.dylib`）、`Ptv_signed_v3`（`kKipwwl.dylib`）、`jincaizb_signed`、`sun_signed`、`wnsr_signed`、`月光_signed_v3`、`77-v8.5.5`（`libQuannengLock.dylib`） |
| 未命中（5） | `33-v8.5.5`、`Ptv_nosignet`、`hongjun_2mfffq`、`sun_nosigned`、`皇冠-v6.9.63` |

**一条被数据否掉的判据**：「bundle 目录名与 `CFBundleName` 不一致」在**全部**
样本上都成立，包括干净的（`33-v8.5.5.ipa` 目录是 `Runner.app`、`CFBundleName`
是 `33`）。用它等于 100% 误报，已弃用，并在测试里钉住了这个事实。

代价写在局限里：只改 bundle 名、或就地改主二进制的重打包**看不到**
（`皇冠-v6.9.63.ipa` 正是这种），那种情况只能靠签名结论。

### 设置 → 环境：补上两处缺失的依赖

**Android SDK 自动探测。** 此前「系统环境」只查 `PATH`。`aapt2` / `apksigner` /
`adb` 随 Android Studio 装好但**不会**自动进 `PATH` —— 于是明明装了 SDK，
设置页照样显示「未找到」，aapt2 解析引擎也用不上。现在顺序是
`ANDROID_HOME` → `ANDROID_SDK_ROOT` → 平台默认路径。

**Java 运行时。** `apksigner` 在 macOS / Linux 上是一段 shell 脚本，末尾是
`exec java -jar apksigner.jar` —— Java 是它的**隐含依赖**，界面上一直看不见。

这里有个必须堵的误报：macOS 的 `/usr/bin/java` 是**桩**，没装 JDK 时它存在、
能执行，打印 `Unable to locate a Java Runtime` 后以 **1** 退出 —— 而 1 正是
apksigner「验证未通过」的退出码。**不先拦下来，缺 JDK 的机器上每个包都会被判成
「签名被篡改」。** 现在先判「启动器起不来」（127 / 桩措辞 / shell 措辞），
命中即「工具不可用」。

设置页因此多了两行只读状态：`Java 运行时`、`codesign 路径`（非 macOS 显示
「仅 macOS 可用」）。两项都不给配置入口 —— 换一个 java 路径不会改变
「装没装 JDK」，`codesign` 在 macOS 上固定 `/usr/bin/codesign`。

### 真实样本暴露的误报（两个 iOS 包）

- **`privateKey` 命中 OpenSSL**：`SSL_CTX_use_PrivateKey`、`d2i_PrivateKey`、
  `privateKeyUsagePeriod` 让「密钥材料」几乎恒亮。`privateKey` 已移出判级 ——
  密钥材料必须落在**钱包语境**里。
- **`mobilesubstrate` 是越狱检测路径**：正常应用会主动探测它来判断设备是否
  越狱。把它当「自带越狱组件」等于把「防越狱」说成「越狱」。已从字符串标记里
  移除，只保留路径 / 组件名判据。
- **Swift 符号名被当成 TRON 地址**：`TaskModifier2VAA12ViewModifierAAMc`
  恰好满足「T + 33 位 base58」，把一条 P3 顶成了 P2。链上地址改为**校验和
  验证**（TRON base58check、Bitcoin bech32），不再靠「长得像」。

### 修复

- **Android「安全 未检测」**：aapt2 解析引擎的分支直接 `return`，从不跑安全
  审计 —— 只有关掉 aapt2 才有结果。已补上。
- **关掉的功能显示成「未检测」**：签名 / 安全在设置里关掉后，概览页仍显示
  「未检测 / 未验证」，像是没跑。现在明确写「已在设置中关闭」。
- 越狱组件在安全页里也单独成项，与「盗 U 风险」并列，不再混在通用列表里。

## 2.8.0 — 2026-10-21

安全分析新增一类风险：**链上资产被盗（「盗 U」）**，Android 与 iOS 都有；
外加一项独立的**越狱 / 内核漏洞利用组件**识别（iOS）。安全页里这两类都单独成项。

### 盗 U 风险：只看能力组合，不下定性

静态分析看不到行为，所以这条规则只把**能签走资产的材料**和**能把它送出去的
通道**摆在一起，按组合判级：

| 平台 | P2 判据 |
|---|---|
| Android | 密钥材料（助记词 / 私钥）+ 通道（无障碍 / 短信，或「上传 + 写死的地址」） |
| Android | 钱包 SDK + 剪贴板 + 写死的链上地址（地址替换三件套） |
| iOS | 密钥材料 + 通道（剪贴板或写死地址） |
| iOS | 钱包框架 + 剪贴板 + 写死地址 |

只有钱包 SDK / 只有地址字面量 → **P3**（正规钱包与交易所都有，单独说明不了
任何问题）。**剪贴板单独出现不报** —— iOS 上复制链接、验证码到处都是。

`confidence` 一律 `independentCapability`：说的是「这些能力同现」，不是
「我们看见它偷了」。正规钱包会被同样点名，这一点写在正文和局限里。

**信号来源三层**：

- DEX 字符串与方法引用（`org.web3j`、`mnemonic`、`getPrimaryClip`…）；
- **原生库字符串**（`.so` 的 `.rodata` / `.dynstr`）—— 钱包的密码学实现常被
  静态链接进 `.so` 且不导出符号，符号表看不到，但 `secp256k1` / `bip39`
  这些常量名还在；
- 清单层权限（无障碍 / 设备管理器 / 通知监听 / 短信）。

链上地址识别覆盖 EVM（`0x`+40 位）、TRON（`T`+33 位 base58）、Bitcoin（bech32）。

### 地址改成**校验和验证**，不再靠正则「长得像」

真实样本上抓到的误报：`TRON address literal: TaskModifier2VAA12ViewModifierAAMc`
—— 这是 **Swift 的符号名**，恰好满足「T + 33 位 base58」，把一条 P3 顶成了 P2。

现在 TRON 走 base58check（`sha256d` 前 4 字节），Bitcoin 走 bech32 的 polymod。
`analysis_model` 是零依赖包，所以自带了一份 SHA-256 与 base58 解码。

### 公开合约地址不算「写死的收款地址」

USDT-TRC20 的合约地址是公开常量，正规钱包都写死它 —— 不过滤的话，
「钱包 + 剪贴板 + 写死地址」会在**每个正规钱包**上命中。已排除：主流稳定币
合约、Uniswap / PancakeSwap 路由、Multicall3、零地址、销毁地址。
**拿不准的一律不收** —— 错收会掩盖真实线索。

### 越狱 / 内核漏洞利用组件（iOS，P1/P2）

真实样本（一个侧载工具箱）里有 `kfd`、`badRecovery`、`multicast_bytecopy`、
`weightBufs`、`dmaFail`、`libchoma`、`libjailbreak`、`libxpf`、`libgrabkernel2`，
而此前审计**一条都没提**。

判据是**组件名**（框架目录名与 dylib 路径），段级比较、不做子串
（`kfdhelper` 不算 `kfd`）。内核漏洞 / 签名绕过 → **P1**（内核读写 =
设备完全控制）；只有越狱基础设施 → **P2**。

### 安全页：两类风险各自单独成项

安全 Tab 顺序：总览摘要 → **盗 U 风险** → **越狱组件**（iOS）→ 其余发现 →
方法论局限。没有发现时这两项**也要出现**（显示「未发现」）—— 整块消失会让
人以为「没查」。

### 「静态分析没看全」时说清楚

三类盲区会往正文追加一句提示（不改判级）：DEX 因预算只读了一部分、
原生库只扫了一段或跳过、原生库**疑似加密/加壳**（扫了 ≥ 1 MiB 但每 4 KiB
连一条 ASCII 串都提不出来）。

### 工具：语料评估脚本

`tool/crypto_corpus_eval_test.dart` 把「估计」换成「实测」：

```
CRYPTO_CORPUS=/path/to/corpus flutter test tool/crypto_corpus_eval_test.dart
```

语料按 `malicious/` `wallet/` `benign/` 分目录。两个口径都报（P3+ 宽 / P2+ 窄），
**解析不了的文件不进分母**，**没有负样本时精确度印 n/a 而不是 100%**，
命中时附上原始字符串样本供人工核对。

### 可信度：说清楚哪些是事实、哪些是推断

这一版有**两种性质完全不同**的结论，不能混着看：

| 规则 | 依据 | 可信度 |
|---|---|---|
| **越狱 / 内核漏洞组件** | 组件名，文件确实在包里 | 高。误报极低；漏报面是「改名重编译」与「静态链接且无残留字符串」 |
| **盗 U 风险** | 能力组合推断 | 中低。正规钱包会被同样点名；漏报面大（混淆、加密字符串、动态加载、运行时拼地址） |

盗 U 规则的召回 / 精确度**目前仍是估计**（约 Android 50–65% / iOS 40–55%），
**没有用标注语料验证过** —— 手上只有 1 个真实样本。要真实数字需要
20 个已知样本 + 20 个正规钱包 + 200 个普通应用。

**没有报出来不等于没有**：这条对两条规则都成立，报告里也这么写。

### 质量

根测试 1,658 + 包内 87 / 143 / 131 / 40 / 25 = **2,084** 条，六个 `analyze`
目标零问题，`dart format` 干净。新增测试覆盖：地址校验和（含 Swift 符号名
误报）、原生字符串扫描、越狱组件识别、盲区提示、判级四档。

## 2.7.3 — 2026-10-20

两件事：**macOS 的「打开方式」终于能找到本程序**，以及 iOS 签名失败时给出
**有证据的**结论（不再是「可能是砸壳」）。

### macOS 文件关联：UTI 写错了地方，`.ipa` 也没声明

反馈：Finder 里右键 →「打开方式」找不到 AppInfoTool（`.ipa` / `.apk` 都不行）。

`Info.plist` 里那份声明有两个问题：

1. **UTI 写在 `UTImportedTypeDeclarations` 里**。那个键的意思是「别人定义了这个
   类型，我只是用它」；而 LaunchServices 要按扩展名匹配，需要**本应用导出**
   那个类型的标签映射。写在 Imported 里，`.apk` 就挂不上去 —— 正是「打开方式里
   没有本程序」。
2. **`.ipa` 根本没声明**（既不在 `CFBundleTypeExtensions`，也不在 UTI 的
   `UTTypeTagSpecification` 里）。所以即使 `.apk` 生效，`.ipa` 也不会出现。

顺带删掉了 `NSDocumentClass` —— 它指向 `$(PRODUCT_MODULE_NAME).Document`，
而本工程没有这个类，声明一个不存在的文档类只会让 AppKit 打开文件时多走一条
注定失败的路径（本程序用 `AppDelegate.application(_:openFile:)` 接文件）。

现在导出两个 UTI（Android 包 / iOS 包），`CFBundleDocumentTypes` 各引用一个，
`LSHandlerRank=Default`。`UTTypeConformsTo` 只到 `public.data` / `public.content`
—— 加上 `public.archive` 会让「归档实用工具」也来抢 `.apk`，双击弹出解压。

> **装完新版本先启动一次应用**：LaunchServices 在应用启动时重读 `Info.plist`，
> 之后「打开方式」里才会出现。之前装过的版本留着旧类型表，不启动一次不会刷新。

### iOS 签名失败：从「可能是砸壳」到「这是砸壳包」

2.7.2 会在签名失败时解释「这意味着什么」，但只能说**可能**是砸壳。这一版补上
证据：读主可执行文件的 `LC_ENCRYPTION_INFO(_64).cryptid`。

| `cryptid` | 含义 | 报告怎么说 |
|---|---|---|
| `0` | 二进制已解密 | 砸壳包的典型特征：代码段被解密后，原签名覆盖的字节已改变，**签名失效是必然** |
| `1` | 仍是加密态 | 那「签名无效」只能是别的原因（打了补丁 / 资源被改） |
| 读不出来 | fat 二进制、没有这条命令、读不动 | 退回按 codesign 的措辞推测；**绝不显示成「已解密」** |

只读文件**开头 1 MiB**：加载命令在头部，而主二进制常有几百 MB，整读进内存
只为取一个 u32 不值得。`readMachOCryptId` 只认单切片（32/64 位、两种字节序），
fat 直接返回 `null`。

**为什么这条重要**：`codesign` 的 `invalid signature (code or signature have been
modified)` 对「砸壳」和「有人打补丁」说的是同一句话，用户没法判断该信谁。
`cryptid` 把这两件事分开，而且它是**文件里的事实**，不是推测。

### 质量

根测试 1,645 + 包内 378 = **2,023** 条（新增 11 条 `cryptid` 解析用例 + 2 条
渲染用例），六个 `analyze` 目标零问题，`dart format` 干净。

## 2.7.2 — 2026-10-20

只动**缩略图自检工具**，应用本身与 2.7.1 完全相同（图标修复不变）。
上一版这个工具在中文 Windows 上「只打出几行 ASCII 就没了」，等于没法用来
排查问题 —— 这一版把它修到能读、能直接回答「为什么图标不出来」。

### 中文输出：不再走 `wprintf`

现象（实机反馈）：双击 `appinfotool_thumbnail_selftest.exe`，只看到
`[step] started` / `exe` / `argc` / `console` 四行 ASCII，后面的中文一个字都没有，
窗口停在「按回车键关闭」，看起来像卡死。

原因：`wprintf` 把宽字符转多字节时依赖当前 locale，默认 "C" locale 下
**非 ASCII 直接丢掉**。试过 `setlocale(".UTF-8")`、`SetConsoleOutputCP(CP_UTF8)`、
`_setmode(_O_U8TEXT)` 三层，在不同宿主（控制台 / 管道 / 服务）下表现并不一致
—— CI 上的结果甚至是「ASCII 全在、中文全丢」。

现在改成两条固定路径，都不依赖任何全局状态：

| 场景 | 写法 |
|---|---|
| 控制台 | `WriteConsoleW` 直接写 UTF-16，系统自己转，任何代码页都对 |
| 重定向到管道 / 文件 | `WideCharToMultiByte(CP_UTF8)` + `fwrite` |

### 无参数时 = 注册诊断（新）

以前无参只打用法 —— 可「图标不出来」的时候用户并不知道该传哪个文件。
现在无参直接查注册，**不需要任何输入**：

- 本目录的 `appinfotool_thumbnail.dll` / `app_icon_extractor.exe` 在不在；
- `HKCU` / `HKLM` 的 CLSID 指向哪个 DLL，那个文件在不在（指向旧目录会单独标出）；
- `.apk` / `.ipa` 的 `ShellEx\{E357FCCD-…}` 挂的是不是我们的 CLSID；
- 最后给一句结论，包括「注册是完整的 → 那就是缓存，重启资源管理器」这条分支。

退出码：`0` = 至少一套注册完整可用，`1` = 没有。

```
== registration diagnostics ==
== 注册诊断 ==
...
== 结论 ==
注册是完整的。若资源管理器仍显示应用图标，基本就是缓存：
  taskkill /f /im explorer.exe 然后 start explorer.exe
```

带参数时行为不变（端到端出图自检），CI 仍然跑那四条断言。

### 顺带修掉一个更根本的坑

MSVC **没有 BOM 就按系统 ANSI 代码页读源文件**。`selftest.cpp` 是 UTF-8 无 BOM，
在英文 CI runner（CP1252）或中文 Windows（CP936）上编译出来的中文字面量都是错的。
给这个目标加了 `/utf-8`，编译结果不再依赖构建机的区域设置。

### CI

新增一步跑无参诊断，断言**退出码 1**（干净 runner 上什么都没注册）+
ASCII 标题 + `CLSID`/`HKCU`/`HKLM` + **中文标题确实出现**。这一条同时守住
「诊断能跑通」与「编码没退化」——上一版的中文丢失就是靠它暴露的。

### 质量

根测试 1,630 + 包内 378 = **2,008** 条，六个 `analyze` 目标零问题，
`dart format` 干净。

## 2.7.1 — 2026-10-20

修 2.7.0 的一个功能缺陷：**资源管理器里所有 `.apk` / `.ipa` 都显示 AppInfoTool
自己的图标**，看不到包自己的图标。另外把缩略图自检工具装进了安装目录。

### 根因：ShellEx 的处理程序 GUID 抄错了

`windows/runner/thumbnail_channel.cpp` 里手写的 `IThumbnailProvider`
处理程序 GUID 是

```
{e357fccd-a995-4576-b01f-ace3639130c9}   ← 2.7.0 里写的
{e357fccd-a995-4576-b01f-234630154e96}   ← 正确
```

后两段完全错。这个错误极其隐蔽：注册表**写入全部成功**、`getStatus` 报
「已注册」、设置页显示「已启用」——但那个 GUID 系统根本不认识，Explorer
从来不会调用我们的处理器，于是回落到 ProgID 的 `DefaultIcon`（应用图标）。
**没有任何报错可查。**

为什么一直没被发现：CI 的自检是直接 `LoadLibrary` 调 `GetThumbnail`，
**绕过注册表**；而真机行为在
`docs/plans/V2.5.0-windows-thumbnail-implementation.md` 里一直标着「未验证」。

修法：不再手写 GUID，改成 `StringFromGUID2(IID_IThumbnailProvider, …)`，
从 SDK 取，抄不错。注册/注销时顺手删掉旧版写错的那条键。

### 另外两处「不点设置就不生效」

即使 GUID 对了，2.7.0 也要用户自己去设置页点「启用」才写注册表：

- **安装器现在直接注册**（`HKLM`，64 位视图）：装完就有图标，不必先打开
  应用、也不必去设置页。卸载时连 `CLSID` 与 `ShellEx` 一起清掉。
- **启动时自动注册**（`SystemThumbnailManager.ensureRegistered`）：便携 ZIP
  没有安装器，靠这条。判据是纯函数 `needsRegistration` —— 已经指向当前 DLL
  就不写，DLL / helper 缺失也不写（写了只会让 Explorer 每次请求都失败）。
  设置页的「停用」会写 `Config.systemIconEnabled = false`，**下次启动不会
  再偷偷打开**。

### 安装包内置缩略图自检工具

`AppInfoTool-<版本>-Windows-x86_64-thumbnail-selftest.zip` 里的三件套，
安装包本来就装了 `appinfotool_thumbnail.dll` 与 `app_icon_extractor.exe`，
缺的只是 `appinfotool_thumbnail_selftest.exe` —— 现在把它装进 `{app}`。

放 `{app}` 而不是子目录，是因为它按**自己所在目录**找 DLL；换目录会直接
报「cannot load」。

用法（图标不出来时先跑它）：

```bat
"C:\Program Files\AppInfoTool\appinfotool_thumbnail_selftest.exe" 某个.apk
```

它会依次打印 LoadLibrary / DllGetClassObject / GetThumbnail 每一步的结果，
把「DLL 层坏了」和「注册或缓存没生效」分开。**发布页那个 zip 仍然保留**，
给没装应用的人用。

### 升级后图标还是旧的？

缩略图/图标有系统缓存，已经看过的文件可能还显示旧图标。按顺序试：

1. 重启资源管理器：`taskkill /f /im explorer.exe` 然后 `start explorer.exe`；
2. 仍不变就换一个从没打开过的目录看新文件；
3. 想确认注册对不对：
   `reg query "HKLM\Software\Classes\.apk\ShellEx\{E357FCCD-A995-4576-B01F-234630154E96}"`
   应指向 `{9C4A7E52-3B7D-4E31-9A4C-6D2F8B1E5A70}`。

### 质量

根测试 1,630 + 包内 378 = **2,008** 条（新增 5 条 `needsRegistration` 的
状态机用例），`flutter analyze --fatal-infos --fatal-warnings` 六个目标零问题，
`dart format` 干净。

## 2.7.0 — 2026-10-20

这一版只动 **Windows 打包与启动行为**：安装包换成仓库自维护的 Inno Setup
脚本，于是向导能选安装语言、选安装目录，装完双击 `.apk` 就能打开；再加了
单实例，双击第二个包不再开新窗口。分析引擎与界面版式**没有变化**。

### 安装向导

安装包此前由 `inno_bundle` 生成，它的脚本生成器把三件事写死了，配置改不出来：

- `DisableDirPage=auto` —— 安装目录页在多数情况下**不显示**；
- `[Languages]` 只有它自己枚举的那几个，**没有简体中文**；
- **不生成 `[Registry]` 段** —— 装完没有任何文件关联。

现在脚本在 `windows/installer/appinfotool.iss`，CI 直接调 ISCC：

| 项 | 做法 |
|---|---|
| 语言选择 | `ShowLanguageDialog=yes`，简体中文 / English / 日本語 / 한국어，默认按系统语言预选 |
| 安装目录 | `DisableDirPage=no`，目录页总是显示；升级时预填上次的位置 |
| 文件关联 | `[Registry]` 写 `.apk` / `.ipa` / `.xapk` / `.apks` / `.apkm` 的 ProgID 与关联，`ChangesAssociations=yes` 让资源管理器立刻刷新 |
| 默认勾选 | 「关联到本程序」是一个可取消的任务，默认勾选 |
| 安全 | `AppMutex` 与应用的互斥体同名：应用在跑时安装/卸载会先要求关闭 |

两个必须记住的细节（都写在脚本头里）：

- **中文语言文件必须保持 UTF-8 with BOM**。Inno 6 靠 BOM 判断 Unicode，
  去掉就按代码页 936 读 —— 中文全乱码，而且**编译不报错**。`.iss` 自身同理。
- **`AppId` 必须与旧版逐字符一致**（`8cdac933-…`，不带花括号），否则老用户
  升级会被当成另一个产品，装出第二份。

### 单实例：双击第二个包不再开新窗口

文件关联的打开命令是 `"apk_info_tool.exe" "%1"`，资源管理器每双击一次就起一个
新进程 —— 连开三个包会得到三个窗口，每个只认识自己那一个文件。

`windows/runner/single_instance.cpp` 用命名互斥体
（`Local\AppInfoTool.SingleInstance`）+ 一个隐藏的消息专用窗口实现：
第二个进程找到那个窗口，`WM_COPYDATA` 把命令行送过去后**自己退出**；
接收方经 `file_association` 通道推 `fileOpened`，恢复窗口、抢一次前台
（发送方先 `AllowSetForegroundWindow` 让出资格），界面切到分析页。

三个边界：

- Dart 侧还没设 handler 时推送会失败，路径留在 `pending_file_path_`，
  由 `getInitialFilePath` 取走 —— 启动瞬间的转发不会丢；
- 点快捷方式（没有参数）也算一次「提到前面」，不会多开窗口；
- **找不到接收窗口时退化成新实例** —— 宁可多开一个窗口，也不能把用户要
  打开的文件吞掉。

### 免安装包补上 VC 运行库

`flutter build windows` 的动态 CRT 依赖 `msvcp140.dll` / `vcruntime140.dll` /
`vcruntime140_1.dll`。此前只有安装器里有（`inno_bundle` 自动加的），
**免安装 ZIP 缺**，干净机器上双击会报「找不到 VCRUNTIME140.dll」。
现在 CI 把缺失的补进 `runner/Release`，安装包与 ZIP 都带上。

### 行为变更

- 安装包不再由 `inno_bundle` 生成，该依赖已移除；产物名仍是
  `AppInfoTool-<版本>-Windows-x86_64-Setup.exe`（由脚本的
  `OutputBaseFilename` 直接给出，不再需要改名步骤）。
- 安装时写的是**机器级**关联（`HKLM`，需要管理员）；应用启动时仍会补一份
  用户级关联（`HKCU`，便携版与「关联被别的程序抢走」靠它）。两边 ProgID
  相同，不会出现两套互相看不见的关联。
- 升级安装会先清空安装目录（`[InstallDelete]`），避免新旧 DLL 混装。

### 已知限制（写在这里而不是藏起来）

- **向导页面与单实例转发没有在 Windows 实机上跑过。** CI 能证明的是
  「C++ 编得过、ISCC 接受这份脚本、安装包产得出来」；「语言页真的出现」
  「第二个包真的复用窗口」需要一台 Windows 机器点一遍。
- **繁体中文不在安装语言里**：Inno 官方不带中文，简体那份用的是社区翻译
  （按 6.5+ 写）；没有找到可靠的繁体 `.isl`，宁可只给简体，也不塞一份
  半成品。
- 免安装 ZIP 版没有安装器，关联仍靠程序每次启动自己登记；Windows 10/11 的
  默认程序由带哈希校验的 `UserChoice` 决定，程序只能「登记为候选」。

### 关于 CI 可观测性

这一版在 Windows 上连红了 5 次，每次只暴露一个问题（引擎里没有
`MethodResultFunctor`；`ISCC /D` 把 `2.6.1` 当表达式解析；自己写的版本
检查把 `ProductVersion=0.0.0.0` 误判成「低于 6.5」；漏了 `[Registry]` 段头）。

前两次失败**只留下一句 `Process completed with exit code 1`** ——
job 日志 API 需要 admin（匿名 403），而 PowerShell 的 `throw` 不产生
check-run 注解。改成「每个失败分支先 `::error::` 再退出，并把 ISCC 输出
末尾 8 行也变成注解」之后，后两次都能一眼看到原因。**先修可观测性，再修 bug。**

### 质量

根测试 1,625 + 包内 378 = **2,003** 条，`flutter analyze --fatal-infos
--fatal-warnings` 六个目标零问题，`dart format` 干净。

## 2.6.1 — 2026-10-19

功能与 2.6.0 **完全相同**，只推进版本号并补上 CI 的诊断能力。

### 为什么有这个版本

v2.6.0 的 tag 已经推上去，但 `build-windows` 的缩略图自检失败，
而 `create-release` 硬依赖 Windows 成功 —— 于是 **Release 没有创建**。
这个失败在 v2.6.0 之前就存在（自检从软门禁改回硬门禁之后，每一次 main
运行都失败在同一步），不是 2.6.0 引入的。

### CI 诊断（这一版的实际改动）

失败本身不可怕，可怕的是**看不到为什么失败**：job 日志 API 需要 admin
权限（匿名 403），`::error::` 又不会变成 check-run 注解 —— 注解里只有一句
`Process completed with exit code 1`。两条措施：

- 自检的完整输出写进 `$GITHUB_STEP_SUMMARY`（运行页面直接可见，不需要凭据）；
- **退出码即诊断码**：`11` 自检 exe 缺失 / `12` 拷 DLL 失败 / `13` 拷
  extractor 失败 / `14`–`17` 四条断言各一个码。注解里那句 `exit code N`
  是公开可读的，这样下次失败能直接定位到具体断言。

顺带修了 `:run` 子程序里的 `%ERRORLEVEL%`（解析期展开，拿到的是上一条命令
的值，改成 `!ERRORLEVEL!`）。

### 结果

加上诊断之后的那次 main 运行（`39273816507`）**Windows 自检通过了** ——
四个产物（`windows-release` / `windows-thumbnail-selftest` / `macos-dmg` /
`linux-appimage`）都产出了。

**但确切机制没有确认。** 最可能的一条是：自检程序在
`OwnsConsole() && !IsRedirected()` 时会停下来等回车（`PauseIfNeeded`），
而这次改动把它的 stdout 重定向进了日志文件 —— `_isatty` 变成 false，
于是不再走那条分支。也可能是原本就间歇性失败（`GetThumbnail` 要起子进程，
受负载影响）。写在这里而不是当成「已修复」，是因为下次再红要能第一时间想到
这两个方向。

### 已知限制

- Windows 自检的通过**尚未被多次运行验证**；如果它再失败，先看
  Step Summary 里的日志与 `exit code N`（见上一节）。
- 其余限制同 2.6.0（动态分析未做、ARM64E 指针不解、加固壳只识别不脱壳）。

## 2.6.0 — 2026-10-19

这一版只动**分析引擎**，界面版式没有变化。起点是一份独立审计
（`docs/audit/2026-10-19-security-capability-reaudit.md`，77 分）：14 条问题
全部修完，随后按「证据强度 → 交付完整度 → 深度」的顺序补了六批能力。

### 先修的是「说得对不对」

审计最重的一类问题不是漏报，而是**报告的结论与它自己的数据矛盾**：

- `hasCoverageGaps` 恒为真（两个引擎都无条件追加方法论局限），于是告警永远亮着，
  JSON 里它和结构化覆盖在每个样本上都相反。拆成 `hasActualGaps`（结构化缺口 +
  UNKNOWN 级发现）/ `hasDeclaredLimitations`（照实列出边界）。
- `android.nativeHardening` 的 `covered/limit` 数的是「加固得好的库 / 已解析的库」，
  而 `status` 比的是「已解析 / 全包唯一库」—— 面板显示 `8/10` 读起来像覆盖 80%，
  真实是 10/266。改成与 `status` 回答同一个问题。
- 签名块读不出来时，两条签名规则都不报、覆盖表里也没有这个维度 —— 零发现、
  零覆盖、零诊断。补了 `android.signature` 维度与限制说明。
- 未声明 `usesCleartextTraffic` 时 `cleartextPolicy` 一律为 null，
  于是 targetSdk < 28 的老包**漏报**明文流量。改为按 targetSdk 取平台默认值。
- 7 个 `messageCode` 产出了但呈现层没有分支，中文界面静默显示英文。
  补了分支，并加了结构守卫测试（扫四个字段的值表达式）。

### 证据强度

| 能力 | 说明 |
|---|---|
| iOS 选择子表 | 从 `__TEXT,__objc_methname` 读「代码真的会申请哪些权限」，比用途说明强一档 |
| iOS 结构化引用 | 解 `LC_DYLD_CHAINED_FIXUPS`，从 `__objc_classrefs` / `__objc_selrefs` 取代码真正引用的类与选择子 |
| Android 调用链 | 1–4 跳，逐层 BFS 保证最短；只在 OCR 与上传两组标记都命中时建图 |
| ContentProvider 专项 | 从「导出组件」拆出，点名 authority，判 `grantUriPermissions` 与读写权限是否只护住一个方向 |

### 交付完整度

- JSON 新增 `platformFacts`：界面能看到的字段（组件、ABI、语言、密度、分包、
  ICP 备案号、entitlements、URL scheme、嵌套 bundle…）此前**一个都不在导出里**。
- 报告标签本地化（4 个英文标签 + 计数短语进 6 个语言包）。
- 链接入口清单、`<pin-set>` 证书固定声明、SDK 版本（`pom.properties`）。

### 恶意代码排查

新规则 `ANDROID-MALWARE-INDICATORS`：命令执行 / 不落盘 DEX / 静默安装的
**组合**（强 + 任意中 → P2，单独出现 → P3，只有反射不报）。正文与限制里
写死「这是排查线索，不是结论」。

### 破坏性变更

- `reportSchemaVersion` **5 → 7**：`hasCoverageGaps` 改名为 `hasActualGaps`
  （旧字段恒为真，留着会让消费者继续误判），并新增 `hasDeclaredLimitations` /
  `coverageGapCount` / `platformFacts`。
- `IpaInfoPlist.atsExceptionDomains`（`List<String>`）换成 `atsExceptions`
  （逐域标志）；`AndroidComponent` 新增 `readPermission` / `writePermission` /
  `grantUriPermissions`。
- `ANDROID-EXPORTED-COMPONENT` 不再包含 ContentProvider（由
  `ANDROID-PROVIDER-EXPOSED` 单独负责）。

### 已知限制（写在这里而不是藏起来）

- **动态分析没有做。** 实测本机无 emulator、无 AVD、无连接设备；iOS 的
  arm64 设备切片 IPA 在普通 Mac 的模拟器里跑不了。且「在宿主机直接跑未知 APK」
  本身是错的 —— 需要一次性隔离 VM，那不是桌面工具该内置的东西。
- **ARM64E（PAC）的指针格式不解**，报 `unsupported`。解错会产出看起来像真的垃圾。
- **加固壳只识别、不脱壳**（10 家商业壳的原生库名特征）。
- **调用链 ≥3 跳需要建完整调用图**，343 MB 样本约 +3.2 秒；图在 500k 条边处截断，
  截断时局限文案会明说。
- **iOS 节级扫描只覆盖主切片**；`Assets.car` 的 0x02/0x03 压缩仍未实现。

### 质量

根测试 1,625 + 包内 378 = **2,003** 条，`flutter analyze --fatal-infos
--fatal-warnings` 六个目标零问题，`dart format` 干净。Android 规则 21 条、
iOS 30 条、权限目录 28 条、SDK 前缀 25 个。

## 2.5.0 — 2026-10-19

### Windows 系统文件图标（新增，**默认关闭**）

资源管理器里，`.apk` / `.ipa` 现在可以显示各自应用的真实图标，而不是统一的文件图标。

**默认不启用**：需要在「设置 → 系统文件图标」里点一次「启用」。原因是这项功能要往
注册表写 `HKCU\Software\Classes` 下的缩略图处理器登记项——那是往系统里装东西，
不该在用户不知情时发生。点「停用」会精确删掉我们写的那两个键，不碰别的应用。

实现上是一个 **in-proc COM 缩略图处理器 DLL** + 一个**独立进程**的解析器：

```
explorer.exe
  └─ appinfotool_thumbnail.dll        （只做转发）
       └─ CreateProcessW ──► app_icon_extractor.exe   （纯 Dart，AOT）
                                 └─ 读包 → 取图标字节
       ◄── WIC 解码 ──► HBITMAP ──► Shell
```

解析必须在进程外：缩略图处理器由 Explorer 加载，任何解析崩溃都会**带崩整个桌面**。
所以 DLL 只负责「拿路径 → 起子进程（1.5 秒超时即杀）→ 用 WIC 解码」。

同时新增 `packages/app_icon_extractor`：零 Flutter 依赖的图标提取器，
`dart compile exe` 可编成独立可执行文件。它按 density 从高到低取位图，
支持 PNG / WebP / JPEG / GIF（不转码，交给系统 WIC 解码）。

实测覆盖率：本机 31 个真实 APK + 1 个 IPA，**31/32 成功**。唯一失败的是
一个 343 MB 的加固包（资源表里没有可用的图标条目）。

### 已知限制（写在这里而不是藏起来）

- **运行时行为尚未在真机验证过。** CI 证明了能编译、DLL 与 helper 都进了安装包、
  自检程序也能链接，但「资源管理器里真的出现图标」这一条需要 Windows 上人眼看。
  验收清单见 `docs/plans/V2.5.0-windows-manual-acceptance.md`。
- 自适应图标（`<adaptive-icon>` XML）**不支持**：只有这类图标的 APK 会回退到文件图标。
  不退而取前景层——那会显示一个缺了一半的图标，比没有更糟。
- WebP 图标依赖系统解码器。Windows 11 内置；Windows 10 需要 Store 里的「WebP 图像扩展」，
  没有时回退文件图标（不崩、不猜）。
- 小图标 / 列表 / 详细信息视图仍是统一的文件图标——本版只做缩略图。
- 大包首次出图慢：343 MB 的包冷启动约 0.6 秒。

### 分析模块审计的三项修复

- **iOS 可执行文件覆盖率不再虚报全绿。** 分母原本是「传进审计的嵌套数」，受
  24 个的上限截断后仍显示 25/25 covered。真实样本 `sun_signed.ipa` 有 27 个含代码的
  bundle，只解析了 24 个。现在如实带出容器里的总数，截断另出一条限制说明。
- **`android.arsc` 不再把「已解析」报成「缺失」。** 覆盖量原本用
  `locales.length + densities.length` 这个代理指标，单语言单密度的正常应用两项都空，
  于是被稳定地报成「资源表缺失」。
- **`ANDROID-V1-ONLY-SIGNING` 不再与「未签名」混淆。** 判据改为检查
  `META-INF/` 里是否真有 `.SF` + 签名块两件套，并新增 `ANDROID-UNSIGNED` 覆盖
  「两者都没有」的情况。规则数 18 → 19。

### 质量

- 根测试 1,537 → **1,567**；五个包的测试合计 357。
- 新增 `packages/app_icon_extractor`（25 条测试）。
- 新增夹具 `icon-png.apk` / `icon-png-alt.apk` / `icon-adaptive.apk`，
  全部由 `aapt2 link` 生成（`tool/make_icon_fixtures.sh` 可复现），不手拼字节。

## 2.4.16 — 2026-10-19

### 界面

- **详情页恢复为「每字段一张 `Card` + 顶部 `TabBar`」。**

  2.4.15 把详情页改成了「文档流（卡片压平 + 行间分割线）+ 左侧竖排导航」。
  按使用反馈，**整体回退**到改动前的版式。

  回退做得尽量可核对 —— 不是「重新写一份像原来的代码」，而是直接取回旧文件：

  ```
  git checkout a886481^ -- lib/pages/info_page.dart lib/widgets/detail_tab_view.dart
  ```

  ```
  git diff --stat v2.4.14 -- lib/widgets/detail_tab_view.dart lib/pages/info_page.dart
  # 无输出 —— 与 2.4.14 逐字节一致
  ```

  这是比截图更硬的验证：两个文件就是 2.4.14 出厂那份代码，视觉必然一致。

  同一次提交里**保留不动**的是文件关联修复（Windows 注册表 + macOS 指引）——
  两件事本来捆在一个 commit 里，所以没有整体 `git revert`，只回退了界面部分。

### 清理

- 删 i18n 键 `detail_tab.no_data`：只被回退掉的代码使用，留着就是死键。
  四个语言包（zh-CN / zh-TW / zh-HK / en）同步移除后重跑 `dart run slang`。
- 2.4.15 的 CHANGELOG 段落补了一句指向本节，避免读那一版的人以为界面还是新的。

### 质量

- 测试 1,546 → **1,537**（-9，删掉的是只服务于已回退版式的
  `test/detail_tab_view_test.dart`）。

## 2.4.15 — 2026-10-19

### 修复

- **Windows 下 `.apk` / `.ipa` 关联不了 AppInfoTool。**
  两个独立的原因叠在一起：

  1. **安装器根本不写注册表。** 安装包由 `inno_bundle` 生成，它产出的
     Inno Setup 脚本里**没有 `[Registry]` 段**（`script_builder.dart` 只生成
     `[Setup]/[InstallDelete]/[Tasks]/[Icons]/[Run]`），所以装完什么都没有。
  2. **`file_association` 方法通道只有 macOS 实现。**
     `windows/runner/` 下压根没有对应代码，Dart 侧
     `getInitialFilePath` 抛 `MissingPluginException` 被 catch 成 `null`。
     结果是：即使手工关联成功，双击也只是打开一个空窗口。

  新增 `windows/runner/file_association_channel.cpp/.h`：

  - `getInitialFilePath` —— 从命令行参数取启动时要打开的文件。
    要求「不是开关 + 扩展名受支持 + 路径确实存在」，三者缺一不可
    （否则 `--enable-dart-profiling` 会被当成文件路径）；
  - `registerAssociations` —— 写 `HKCU\Software\Classes`，登记
    `AppInfoTool.<ext>` 的 ProgID（描述 / 图标 / 打开命令）并写
    `OpenWithProgids`，让本程序出现在「打开方式 → 选择其他应用」里；
  - `isDefaultHandler` —— 查当前是不是默认，供界面判断要不要给引导。

  **关于「设为默认」**：Windows 10/11 的默认程序写在
  `HKCU\...\FileExts\<ext>\UserChoice`，那个键带哈希校验，**程序不能合法
  改写**。所以只在**没有任何 UserChoice** 时写扩展名默认值；已有用户选择时
  一律不碰 —— 「装完就悄悄抢默认程序」既不合法也不是我们想做的事。

  注册在**每次启动**时做一次（`HKCU`，不需要管理员权限，不阻塞首帧）：
  安装器不写注册表、ZIP 免安装版没有安装器、关联也可能被别的程序抢走 ——
  启动即修复比「只在安装时写一次」可靠。设置页另有「重新登记」按钮兜底。

  覆盖 `.apk` / `.ipa` / `.xapk` / `.apks` / `.apkm`，与
  `kPickableExtensions` 同源派生，不再各写一份。

- **macOS 下「文件关联 → 打开设置」点了没反应。** 原来跳的是
  `x-apple.systempreferences:com.apple.preferences.extensions` —— 两处都不对：
  那是 **macOS 12 及更早**的「扩展」面板锚点，13 重写系统设置后失效（实测
  macOS 27 上 `open` 仍返回 0，但系统设置停在默认页，**没有任何跳转**）；
  而且「扩展」面板管的是 Finder 扩展 / Quick Look 插件，**根本不是文件关联**。

  事实是：**macOS 没有「默认应用」设置面板**，也没有任何 URL scheme 能跳到
  不存在的东西上。文件关联在 Finder 的「显示简介 → 打开方式」里。

  所以 macOS 分支不再「假装能跳转」，改为弹出**四步操作指引**；Windows 的
  `ms-settings:defaultapps` 是真实面板，跳转保留。设置页那一行现在带副标题
  说明两种情况的差别 —— 原来只有「文件关联 + 打开设置」，用户点之前不知道
  会发生什么；Windows 上还多一个「重新登记」按钮。

  新增 10 个 i18n 键（zh-CN / zh-TW / zh-HK / en）：前 5 个是 macOS 的指引
  （`file_association_hint_panel` / `..._hint_manual` / `how_to_set` /
  `file_association_steps` / `got_it`），后 5 个是 Windows 的登记状态
  （`file_association_register` / `..._hint_registered` /
  `..._hint_register_failed` / `..._register_ok` / `..._register_failed_hint`）。

### 界面

- **详情页 6 个 Tab 改成「文档流 + 左侧竖排导航」。**
  此前每个字段一张 `Card`（`info_page` 里有 35 处
  `Card(child: TitleValueLayout(...))`），每个卡片自带 4px 外边距、圆角边框
  与表面色，屏幕上是一列**互不相连的小盒子** —— 扫读时视线要不断跨越边框，
  读起来像清单而不像报告。

  三处改动：卡片压平（`detailDocumentTheme`，用主题覆盖而不是改 43 处调用点）、
  行间细分割线（`DetailRowDivider`，标题后不画）、左侧竖排导航
  （≥ 720px 时 220px 竖排 + 文档流，窄窗口退回顶部 TabBar）。

  `_SectionHeader` 提升为公开的 `DetailSectionHeader`
  （`lib/widgets/detail_section.dart`）：`DetailTabView` 需要靠类型判断
  「这一项是标题」才能决定要不要画分隔线。

  > **这套界面在 2.4.16 已整体回退。** 保留本段是为了让读到 2.4.15 的人
  > 知道那一版长什么样、为什么改；回退原因见 2.4.16。

### 质量

- 测试 1,531 → **1,537**（+6，全在文件关联的守卫上）。
- 新增 `test/file_association_consistency_test.dart`（6 条）。这个守卫
  **第一版是假的**：从整个 C++ 文件抓 `L".xxx"` 字面量，而 `associations`
  数组里恰好也有同样的扩展名 —— 于是「把 `kSupportedExtensions` 里的
  `.apkm` 删掉」这个真实破坏**测不出来**。改成只解析那一个数组后，同样的
  破坏立刻报「Dart 里多出的：{.apkm}」。

### 未验证项（写清楚，不粉饰）

- **Windows 编译与注册表写入在本机无法验证**（本机是 macOS）。C++ 侧只做过
  Flutter Windows C++ API 的签名核对：`EncodableList = std::vector<EncodableValue>`、
  `MethodChannel(BinaryMessenger*, const std::string&, const MethodCodec<T>*)`、
  `engine->messenger()` 均对照 Flutter 引擎源码确认。真正的编译验证在 CI 的
  `build-windows` job。
- 「已经关联成功、双击能打开」这一步只能在 Windows 真机上验；本机没有环境。

## 2.4.14 — 2026-10-18

> 安全分析能力审计（`docs/audit/2026-10-18-security-analysis-capability-audit.md`）
> 提出的 7 项建议**全部落地**。评分 65 → **74/100**。
> 核心不是「多查了什么」，而是**让报告里的覆盖率数字说真话**。

### 安全修复

- **原生库覆盖率此前是虚高的。** 抖音 343 MB 的包有 **266 个唯一库名**，
  只扫了 24 个，覆盖表却写「24/24 已覆盖」—— 因为 `limit` 用的是「传进审计
  的条目数」，而 `selectLibraries` 挑剩下的 242 个库**没有任何消费者**，
  在报告里完全不可见。现在 `limit` 用全包唯一库名数，`status` 把「选择阶段
  被跳过」也算 `partial`，并新增一条带数量的未扫描说明。
  **修后：`partial 24/266` + 「242 个原生库完全没有被扫描」。**
- **大包字符串扫描只覆盖约 11%，而覆盖表看不出比例。** `dex.strings` 的
  `limit` 改为 DEX 总字节。实测：抖音 **11.0%**、`49af6cnn` 90.0%、
  `138_1018` **5.8%**（一个 145 MB 的单 DEX 只扫了前 8 MiB）。
- **iOS 主可执行文件有 47% 没扫。** 单文件预算 16 → **64 MiB**。
  `sun_signed.ipa` 的主二进制 34.3 MiB，原先后 19.2 MiB 完全没看 ——
  2.4.13 那个「声明了相机但没实现」的误报就是这么来的。
  **修后 `ios.macho.strings` 从 `partial` 变 `covered`，`IOS-CAMERA` 正常产出。**
- **iOS 原生符号只扫主可执行文件。** 25 个可执行文件里 24 个的符号表没看。
  现在嵌套 bundle 一并扫描：`ios.nativeSymbols` 从 `covered 1` 变
  **`covered 25/25`**（并有了分母）。
- **权限重复声明产生重复发现项。** 抖音把 `ACCESS_COARSE_LOCATION` 声明了两次，
  界面出现两张一模一样的卡片。按 `(name, maxSdkVersion, sdk23Only)` 精确去重 ——
  同名但 `maxSdkVersion` 不同的仍是两条（一条可能已过期、一条仍生效）。

### 新增检测

- **`ANDROID-RULE-G`**：敏感数据来源 + 上传。此前 6 条组合规则里 4 条是图片链，
  而「通讯录 / 短信 / 定位 / 录音 / 剪贴板 / 设备标识 → 上传」这类最常见的外传
  模式**一条规则都没有**，只有 INFO 级权限条目。
  **按来源稀有度分级**：通讯录 / 短信 / 录音 → P2（正常应用里「读这些 + 上传」
  并不常见），定位 / 剪贴板 / 设备标识 → P3（几乎每个应用都有，一律 P2 会让这条
  规则在九成应用上出现，读者会学会忽略它）。
  三条防误报约束都写了测试：只有来源不报、只有上传不报、只有字符串线索时
  `dataTransform` 留 null。
- **iOS 通讯录 / 定位 / 麦克风的「声明 vs 实现」双向对照**：
  有 API 没声明 → `IOS-USAGE-MISSING-FOR-API`（P2，运行时会崩、上架被拒）；
  有声明没 API → `IOS-USAGE-WITHOUT-API`（info，过度声明）。
  麦克风刻意不收 `AVAudioSession`（播放也要用），反向检查则把 `AVCapture`
  也算作实现证据（`AVCaptureSession` 配音频输入同样能录音）。
- **Android 相机 API 与录屏**：新增 `android.hardware.camera2` /
  `android.hardware.Camera` 标记（此前「能不能拍照」只能从权限推）；
  `MediaProjection` 从 OCR 线索里摘出来，单列 `ANDROID-SCREEN-CAPTURE`（P3）——
  录屏抓的是画面，不是识别文字。
- **`ANDROID-SPECIAL-ACCESS`**（P3/confirmed）：无障碍服务 / 设备管理器 /
  通知监听。判据是**清单里组件的 `android:permission="...BIND_*"`**，
  不是 DEX 字面量 —— 后者在真实样本上立刻误报：飞牛TV 的「无障碍」来自
  Material 的 `MaterialAutoCompleteTextView` 查询 `AccessibilityServiceInfo`，
  子串匹配把 UI 库的正常调用算成了无障碍服务。修后只有真正声明了
  `BIND_ACCESSIBILITY_SERVICE` 的包（如抖音）才报。
- **三个新标记**：`TelephonyManager`（设备标识）、`ContactsContract`（通讯录）、
  `DexClassLoader`（运行时加载）。最后一个**不产出风险结论**，只进「覆盖不足」——
  被加载的代码不在归档里，静态分析的结论对那部分不成立。
- **`ANDROID-RULE-F` 补证据**：否定结论也要说明「查了什么」（N 个 DEX /
  M 个调用点），否则它与「根本没查」在数据上无法区分。

### 质量

- 测试 **1,303 → 1,408**（+105）。新增 `audit_coverage_honesty_test.dart`（9）、
  `android_sensitive_source_rule_test.dart`（10）、
  `audit_permission_and_rulef_test.dart`（6）、
  `ios_native_symbols_nested_test.dart`（7）、
  `android_sensitive_source_extended_test.dart`（19）、
  `ios_usage_capability_matrix_test.dart`（15）、
  `android_camera_and_screen_capture_test.dart`（8）、
  `android_manifest_hygiene_test.dart`（19）、
  `manifest_attr_resolution_test.dart`（12）、
  `framework_attr_names_test.dart`（5，在 `packages/apk_parser`）。
- 真实样本回归：抖音 55/55 DEX、端到端 **14.13 s**；
  `sun_signed.ipa` 静态解析 **239.9 ms**（+7.8%，预算从 16 提到 64 MiB 的代价）。
- **验证轮已把这几项做完**（见下一节）：界面目视、NSC 展开、真实 XAPK、
  联网下载、Windows / Linux。

### 第四轮：清单配置维度 —— 以及两处「输出正常但内容是错的」的解析缺陷

#### 新增检测（清单层，此前完全没查过）

- **`ANDROID-DEBUGGABLE`（P1）**：`android:debuggable="true"` 出现在发布包里，
  任何人拿到设备就能 `run-as` 进应用、读内存、替换代码。
- **`ANDROID-EXPORTED-COMPONENT`（P2 / P3）**：导出且没有 `android:permission`
  保护的组件。有 `ContentProvider` 时 P2（直接暴露数据），否则 P3。
  **启动页（MAIN/LAUNCHER）排除** —— 它必须导出，报它等于每个应用都报一条；
  `exported` 未声明时不替平台猜默认值（默认取决于 intent-filter 与 targetSdk）。
  实测抖音有 **159 个**，正文只点名前 12 个（provider 优先）并明写「另有 N 个」，
  证据行上限 20 —— 6 KB 正文 + 159 行证据只会让人跳过整块面板。
- **`ANDROID-ALLOW-BACKUP`（P3）**：显式 `allowBackup="true"`，`adb backup`
  可整包导出应用私有数据。只报显式 true；未声明时默认也是 true，
  但那样每个包都会报。

#### 修掉的解析缺陷（严重性高于上面三条新规则）

- **框架属性表 63 条里 51 条 ID 错位。** `_kFrameworkAttrNames` 把
  `0x01010010` 记成 `resource`（实为 **`exported`**）、`0x01010280` 记成
  `screenSize`（实为 **`allowBackup`**）、`0x01010018` 记成 `debuggable`
  （实为 `authorities`）…… 而 `_resolveStringOrResourceId` 是**表优先**的
  （混淆包会重写字符串池里的属性名，资源 ID 改不动）。于是
  `android:exported` / `debuggable` / `allowBackup` / `usesCleartextTraffic`
  在**所有真实包**上都读不到 —— 意味着 **`RULE-D`（明文流量）从上线起就在
  真实包上静默失效**，`AndroidComponent.exported` 恒为 `null`。
  **单测一直是绿的**，因为用例都手工构造 `ApkMeta`：测的是「拿到一个 bool
  之后规则怎么判」，不是「这个 bool 能不能从字节里拿到」。
  修法：表重写为 aapt2 权威值并**裁剪到解析器真正消费的 20 条**；新增
  `packages/apk_parser/test/fixtures/android_34_attrs.txt`（aapt2 输出的
  1,545 条快照）逐条比对；新增 `test/fixtures/apk/attr-fixture.apk`
  （`aapt2 link` 真实产出）走完整条「字节 → ApkMeta」链路。
- **每一个 `true` 都被读成 `false`。** AXML 的 `tvData` 按**有符号** 32 位读，
  而 `true` 的规范编码是 `0xffffffff`（即 `-1`），旧代码写
  `data == 0xffffffff` —— 永远不成立。这比「读不到」更糟：读不到至少是 `null`
  能被发现，读成 `false` 是一个看起来很正常的具体值。改成平台侧同一条判据
  （非 0 即真）。

#### 属性一旦能读，两个事实错误立刻显形

- **`RULE-D` 与 `networkSecurityConfig` 的优先级。** 修完上两条后，5 个真实包
  里 **4 个** `usesCleartextTraffic=true`，规则 D 以 **P1** 出现在 80% 的应用上。
  而 AOSP `ApplicationInfo` 明确写着：API 24 起，只要声明了
  `android:networkSecurityConfig`，`usesCleartextTraffic` **就不再生效**。
  也就是说其中 3 个（抖音、飞牛、飞牛TV）的报告是**事实错误**，不只是说得太重。
  当时的处理是：NSC 存在时这一维**不予判定**，并在覆盖率里单列
  `android.cleartextPolicy`（partial + 说明），**不能静默消失**。

  > **这一步走错了，见下面「验证轮」§1。** 「属性被忽略」不等于「策略不成立」：
  > 真正该做的是**打开那份 NSC**。展开后这 3 个包的
  > `base-config cleartextTrafficPermitted="true"` —— 它们确实允许明文，
  > 规则 D 原本就报得对；「不判定」反而会把真发现吞掉。
- **导出组件列表刷屏。** 见上面的点名上限。

#### 评分

安全分析能力 **78 → 81 / 100**（`docs/audit/2026-10-18-security-analysis-capability-audit.md` §12）。
新增的是清单配置维度；更值钱的是修正了两处「输出看起来正常但内容是错的」缺陷 ——
它影响的是**已有**结论的可信度。

### 验证轮：把上一轮列的「未验证」逐项做掉

五项里 **三项通过、一项部分通过、一项做不到**，并且**抓到一个让真实下载
100% 失败的 bug**。测试 1,408 → **1,430**。

#### 1. NSC 真正展开 —— 并推翻了上一轮的结论

上一轮的处理是「声明了 `networkSecurityConfig` 就不判定明文策略」。推理没错
（属性确实被平台忽略），**结论错了**：真正该做的是**打开那份 XML**。

现在走完整条链路：资源 id → `resources.arsc` 里的文件路径 →
归档条目（有界读取）→ AXML → `NetworkSecurityConfigInfo`。
顺带给 AXML 补了**文本节点**：`<domain>api.example.com</domain>` 的域名在
`RES_XML_CDATA_TYPE` 里，此前是显式跳过的 —— 不补就只能数出「有 2 条规则」。

真实样本（aapt2 独立核对）：抖音 `r/7cm.xml`、飞牛与飞牛TV `res/8G.xml`，
三份都是 `base-config cleartextTrafficPermitted="true"` —— **它们确实允许明文**，
规则 D 原本就报得对。上一轮说的「3 个是事实错误」是错的；按「不判定」上线
反而会把这 3 个真发现静默吞掉。

证据改为指向真正生效的那份配置（`network security config (res/8G.xml) /
base-config`），并新增 `SecurityEvidenceSource.networkSecurityConfig` ——
否则界面上会打「AndroidManifest.xml」的标签，而证据行写的是 `res/8G.xml`。

#### 2. 界面目视：换了一条路

`RepaintBoundary.toImage()` 在本机**会让整个测试进程被 SIGKILL**（退出码 137，
无任何输出，关掉工具沙箱也一样）。改走 web 构建 + 无头 Chrome 截图，
步骤与症状记在 `docs/notes/ui-snapshot.md`。

看到的：抖音的导出组件卡片 12 个名字 + 「另有 147 个未列出」，约 10 行；
规则 D 正文是中文；覆盖率面板出现「明文流量策略 1/1」；
三种夹具在 920px 宽下都没有溢出与竖排文字。

#### 3. 联网下载：抓到 `Content-Encoding` 缺陷（本轮最值钱的一条）

第一次真的联网跑，build-tools **100% 失败**：

```
incomplete download: got 81933386 of 81667633 bytes
```

收到的比声明的多 265,753 字节 —— `HttpClient` 默认 `autoUncompress: true`，
`Content-Length` 是**编码后**长度而流里给的是**解码后**字节。同一个原因还让
索引下载的进度变成 **946%**。

修法：完整性检查只在 `compressionState == notCompressed` 时比字节数
（真正的完整性由 SHA1 校验保证）；编码过的响应进度报「总量未知」。

修复后真实下载通过：index ✓ → archive ✓ → **SHA1 verified** →
`build-tools/37.0.0/aapt2` 可执行（`aapt2 version` 退出 0）→ 临时目录无残留。
新增 `tool_download_encoding_test.dart`（2 条），并已确认这两条在旧实现下变红。

#### 4. 真实 XAPK：只做到部分

APKPure 的下载端点对非浏览器客户端一律 **403**（带 UA/Referer 也一样），
没能下到线上样本。退一步：容器按公开规范自打，内层 APK 用 `aapt2 link --split`
真实产出，`manifest.json` 里刻意把同一分包列两次。

验证到：`getSplitApks` 去重后返回 2 条、返回的是**归档条目名**、
两条都能被 `ApkReader` 解析（base 有启动页，config split 没有应用级字段）。
**没验证到**：真实打包器的边角字段、obb 展开、真机 `adb install-multiple`。

#### 5. Windows / Linux：只能静态审计

CI 有 `build-windows`（windows-latest）与 `build-linux`（ubuntu-latest）两个 job；
平台分支逐项核对过（`.exe`/`.bat` 后缀、`PATH` 分隔符与 `PATHEXT`、
`chmod` 由 `!Platform.isWindows` 挡住、`explorer.exe`/`open`/`xdg-open` 齐全）。
本轮新增的 NSC 展开只用归档条目名（`/` 分隔）做 `archive.findFile`，
**从不落到文件系统**，不受平台分隔符影响。
**没验证到**：真机运行、文件关联注册、安装对话框里的 `adb` 调用。

#### 评分

安全分析能力 **81 → 82 / 100**。方法论上的收获比分数重要：
**五个「未验证」里两个一验就发现了真缺陷**（NSC 结论是反的、下载 100% 失败），
而它们此前都通过全绿的门禁 —— 「测试全绿」只证明已写下的断言成立，
不证明没写的那部分对。

### 第一档：把「数据已经在手但没人读」的四项接上

上一轮盘点出的第一档全部落地。测试 1,430 → **1,456**。

| 缺口 | 此前的错误结论 |
|---|---|
| `android:sharedUserId` | 与同签名应用共享沙箱这件事**完全不可见** |
| `android:protectionLevel` | 导出组件只要写了 `android:permission` 就当「受保护」 |
| `fullBackupContent` / `dataExtractionRules` | `allowBackup="true"` 就说「整包数据可被备份」 |
| iOS `get-task-allow` | iOS 侧**没有** debuggable 这条规则（Android 侧是 P1） |

#### 新增规则

- **`ANDROID-SHARED-USER-ID`（P2）**：声明了 `sharedUserId`，与同签名的其它
  应用共享 UID 与沙箱。只报声明事实（是否真有同 UID 应用装在设备上无法静态判断）。
- **`ANDROID-EXPORTED-COMPONENT` 的语义修正**：`android:permission` 指向
  **本包自己声明**且 `protectionLevel` 不是 `signature` 的权限时，视为
  **没有保护** —— `normal` / `dangerous` 级权限任何应用都能申请。
  正文措辞随之换成 `without an effective android:permission guard`，
  并新增 `android.exported_component_weak` / `_weak_many` 两个文案。
  框架权限与别包声明的权限看不到级别，**保守当成受保护**（猜错要偏向不误报）。
- **`IOS-GET-TASK-ALLOW`（P1）**：描述文件授予 `get-task-allow=true`，
  调试器可附加进程。这是 iOS 的 `debuggable` —— 此前两侧能力不对称。
- **`IOS-PUSH-SANDBOX`（P3）**：`aps-environment="development"`，
  推送绑定沙箱环境，说明是开发签名。
  刻意**不报** `keychain-access-groups` / `application-groups` /
  `associated-domains` —— 正常应用里太常见，报了读者会忽略整个面板。

#### 语义修正（比新规则更值钱）

- **备份被规则关掉时不报**：`fullBackupContent="false"`（API 23–30）或
  `dataExtractionRules="false"`（API 31+）会彻底关闭自动备份，
  此时再报 `allowBackup="true"` 是**事实上不成立**的发现。
- **备份规则文件要在证据里点出来**：只列引用形态（`@res/0x...`）。
  实测飞牛写了 `fullBackupContent="true"` —— 那不是这个属性的合法值，
  把它当「有规则清单」列出来等于替平台解释一个无效值。
- **iOS 覆盖率新增 `ios.entitlements`**：没有 `embedded.mobileprovision`
  （App Store 分发把授权项放在签名里）时标 **notApplicable**，
  不能说成「已覆盖、没问题」。

#### 真实样本抓到的第一个实例

抖音有 **2 个**导出 receiver（`CardLifecycleReceiver` /
`CardProjectStatusReceiver`）只由
`com.ss.android.ugc.aweme.permission.sendXiaoYiCardInfo` 保护，而这条权限
**没有声明 protectionLevel**（平台默认 `normal`）—— 任何应用都能申请到它，
等于没有保护。导出组件从 159 变成 **161**。

同时修了一个呈现缺陷：证据上限 20 条，按类型排序时 activity 排最后，
这 2 个弱权限组件正好被挤出上限 —— 正文说「effective guard」而 20 条证据
全写「without android:permission」，读者会认为工具在乱说。
现在弱权限证据优先列，**正文声称了什么，证据里就有对应的一条**。

#### 又一次「值读到了但形态不对」

`android:protectionLevel` 在 AXML 里是**整数标志位**（`0x0`=normal、
`0x2`=signature），不是字符串。按字符串找 `"signature"` 永远找不到，
规则会静默不生效。这是本项目第三次踩这一类坑（前两次：属性 ID 错位 51/63、
布尔值 `0xffffffff` 被读成有符号 `-1`）。
现在 `protectionLevelValue` 按位解析，`protectionLevelText` 输出
`signature|privileged` 这种可读形态供证据行使用。

### 第二档：签名方案、WebView 桥、权限交叉核对、iOS 组合规则

测试 1,456 → **1,491**。

#### 新增：APK Signing Block 解析（回答「有没有 v2+ 签名」）

签名结论此前**完全**交给 `apksigner`，于是没装工具就一律「未验证」，
也看不出「**只有 v1 签名**」。后者不是学术问题：v1（JAR）只保护 ZIP
**条目内容**的摘要，**不保护 ZIP 结构** —— 往归档里塞入额外条目
（额外的 dex / 资源 / so）不会让 v1 失效，那是重打包最省事的形态。

现在读 EOCD → 中央目录偏移 → 往前 24 字节找 `APK Sig Block 42` →
按 pair 解析 v2 (`0x7109871a`) / v3 (`0xf05368c0`) / v3.1 (`0x1b93ad61`)。

**分工不变**：只回答「块在不在、里面有哪些 id」，不验证任何签名。
`readSigningSchemes` 的失败路径与「没有签名块」严格分开 ——
`parsed == false` 绝不折成 `v1Only`，那是把「我们没看到」说成
「这个包只有 v1 签名」。

真实样本与 apksigner 逐条一致：

| 样本 | 本项目 | apksigner |
|---|---|---|
| `49af6cnn-1018` | `[v2, v3]` | v1/v2/v3 = true/true/true |
| `app.apk` | `[v2]` | v1/v2/v3 = false/true/false |
| `抖音-v40.7.0` | `[v2, v3]` | — |
| `飞牛-v1.37.1` | `[v2]` | false/true/false |
| `飞牛TV-v1.4.1` | `[v2]` | — |

新增规则 **`ANDROID-V1-ONLY-SIGNING`（P3 / independentCapability）**：
只报签名方案事实，**不**推断「被篡改」—— v1-only 的包完全可以是合法有效签名。

#### 新增：`ANDROID-WEBVIEW-BRIDGE` —— 从 P2 降为 P3，理由是真实样本

`addJavascriptInterface` 是 Android 最经典的 RCE 面，一开始给了 P2。
真实样本上 **5 个包有 4 个命中**，而证据显示调用点**全部来自第三方 SDK**：

| 样本 | 调用点来自 |
|---|---|
| `49af6cnn` | Adjust、极验 Geetest、hCaptcha、神策 |
| `app.apk` | 极光推送、Facebook AppEvents、网易易盾 |
| `抖音` | 字节 webx / 小程序容器 |
| `飞牛` | flutter_inappwebview 插件 |
| `飞牛TV` | 无 |

验证码 / 统计 / 社交分享这类 SDK 必须用 JS 桥才能工作，它几乎是每个
现代应用的标配。按 P2 报等于在 80% 的应用上出现 —— 与 RULE-D 同一类错误。
改成 **P3 + 正文与 limitation 都说明「多数来自第三方 SDK，先看调用点」**。

#### 新增：`ANDROID-PERMISSION-WITHOUT-API`（P3）

iOS 早就有 `IOS-USAGE-WITHOUT-API`（声明了没用），Android 侧没有对应物。
现在只对**判据明确**的权限做交叉核对（读通讯录必然碰 `ContactsContract`、
读短信必然碰 `SmsManager`）—— `WRITE_EXTERNAL_STORAGE` 这类可能只走
`java.io.File` 的**不编目**，硬判会误报。

两道闸：**没扫过 DEX 就不判**（「没看到」不是「没有」）；`sdk23Only`
的声明不参与（生效条件无法静态判定）。

真实样本抓到 1 例：抖音声明了 `READ_CONTACTS`，40 个 DEX 里没有
`ContactsContract`。

顺带修了一个既有误判：`RECORD_AUDIO` 的代码证据此前只认 `MediaRecorder`，
用 `AudioRecord` 直读 PCM 的应用会被判成「声明了没用」。已补
`recording-audiorecord` 标记。

#### 新增：`IOS-RULE-G` —— iOS 缺的那条组合规则

Android 有 `ANDROID-RULE-G`（通讯录 / 短信 / 录音 → 上传），iOS 只有
A/B/C/E/F。现在补上，分级按来源稀有度：通讯录 / 麦克风 → **P2**，
只有定位 → **P3**（`IOS-RULE-G-COMMON`）—— 定位几乎每个应用都有。

三条规则各自成立不合并：C 是图片链、E 要后台、G 只要两段。

### 第三档：原生库二进制加固 —— 以及一个只在真实包上才看得见的发现

测试 1,491 → **1,520**。

#### 新增：`ElfHardening`（NX 栈 / RELRO / BIND_NOW / 栈保护 / strip）

读程序头与动态段，不反汇编：

| 属性 | 判据 |
|---|---|
| NX 栈 | 有 `PT_GNU_STACK` 且 `p_flags` 不含 `PF_X` |
| RELRO | 有 `PT_GNU_RELRO` |
| BIND_NOW | `DT_FLAGS & DF_BIND_NOW` 或 `DT_FLAGS_1 & DF_1_NOW`（**两个都要查**）|
| 栈保护 | `.dynsym` 里导入 `__stack_chk_fail` |
| 已 strip | 没有 `.SHT_SYMTAB` 节 |

三个容易错的二进制细节：`p_flags` 在 64 位位于偏移 4、**32 位位于偏移 24**；
`DT_FLAGS` 与 `DT_FLAGS_1` 是两个 tag；`.symtab` 会被 strip 掉，所以栈保护
必须查 `.dynsym`。

#### 最重要的决定：这一维**只报一条**

实测 4 个真实包的 **386 个** arm64 `.so`（`llvm-readelf` 逐个数）：

| 属性 | 不满足的库数 |
|---|---|
| 可执行栈 | **0** |
| 缺 RELRO | **1**（Flutter 的 `libapp.so`，Dart AOT 快照）|
| 缺 BIND_NOW | **1**（同一个）|
| 未 strip | **0** |

NDK 默认就带 `-z relro -z now` 与 NX 栈。所以：

- **只对「可执行栈」产出 `ANDROID-NATIVE-EXEC-STACK`（P2）** —— 没有哪种正常
  构建需要它，出现即缺陷；
- 缺 RELRO 写进覆盖率的说明（`android.native_hardening.some_without_relro`），
  因为它是合法构建选择，逐库报会命中**所有** Flutter 应用；
- 覆盖率给**数字**（「386 个库里 385 个是 Full RELRO + NX」），不逐库列举。

#### 顺带抓到一个只在真实包上出现的发现

抖音的 `lib/arm64-v8a/libsm_impl.so`（162,912 字节）头部是 **`dex\n035`** ——
**不是 ELF，是一段 DEX 字节码**。文件名完全合规（`lib*.so`、在 `lib/arm64-v8a/` 下），
**只看名字的检查永远发现不了**。

新增信号 `HardeningSignal.dexDisguisedAsNativeLibrary`（`strong` 级）。
它与既有的 `dexHeaderNotStandard` 是反向的两件事：

| 信号 | 含义 |
|---|---|
| `dexHeaderNotStandard` | 文件名像 DEX，内容不是 |
| `dexDisguisedAsNativeLibrary` | 文件名像原生库，**内容是 DEX** |

后者是具体的隐藏手法：只扫 `classes*.dex` 的工具完全看不到这段代码，
运行时用 `DexClassLoader` 从 `lib/` 目录直接加载。

#### 夹具

七个 `.so` 由 **NDK 25.1** 的 clang 真实编译（`hardening-native.c`），
期望值用 `llvm-readelf` / `llvm-nm` 独立核对：
`default` / `execstack` / `norelro` / `partial-relro` / `no-canary` /
`canary` / `canary-stripped`。

其中 `hardening-default` 是一个**反例夹具**：同样的源码与默认 flags，
它没有 `__stack_chk_fail` —— 所以「没有这个符号」不能读成「没开栈保护」。

### 第四档：第三方服务类 SDK 盘点 —— 以及一次「在最需要它的包上返回 0」的返工

测试 1,520 → **1,520**（新增 24 条在 `apk_parser` 包内）。

#### 先量，再决定收哪些前缀

候选 60 个前缀在 4 个真实包（86 DEX / 431 MiB）上量了一遍：

| 前缀 | 4 个包里的命中数 |
|---|---|
| `okhttp3` | **4** |
| `com/google/gson` | **4** |
| `com/google/android/material` | **4** |
| `com/airbnb/lottie` | **4** |
| `com/geetest` | 1 |
| `com/hcaptcha` | 1 |
| `com/sensorsdata` | 1 |
| `com/tencent/bugly` | 1 |

前四个是**基础工具库**（HTTP / JSON / UI / 动画）—— 它们出现在几乎每个应用里，
列出来等于「每个应用都有第三方库」，一句废话。所以目录**只收有服务含义的**
24 个：统计归因、推送、验证码风控、社交登录、地图、崩溃上报、对象存储、RTC。

#### 一次返工：`string_ids` 取代字节扫描

第一版复用 `DexClueScanner`（暴力扫全部字节、单 DEX 8 MiB、总计 48 MiB）。
真实样本立刻打脸 —— **抖音 55 个 DEX 命中 0 个**，而直接搜字节能找到 175 次
`com/tencent/mm/opensdk`。

量了成本才看清原因：

| `maxTotalBytes` | 耗时 | 命中的服务类 SDK |
|---|---|---|
| 48 MiB（生产默认） | 1.9 s | **0 个** |
| 128 MiB | 5.2 s | 2 个 |
| 512 MiB | 14.4 s | 3 个 |

**不是阈值的问题，是位置的问题**：DEX 的 `string_data` 在文件后半部分
（头 → id 表 → class_defs → data），单文件 8 MiB 的上限把它整段截掉了。
抖音的 DEX 平均就有 8 MiB —— 也就是说**在最需要这个功能的包上，它返回 0**。

改成按 `string_ids` 精确索引（`SdkInventoryScanner`）：读 DEX 头两个字段、
按每个 `string_id_item` 的偏移跳到 `string_data_item` 读前缀，不需要扫全部字节。
结果：

| 包 | 修复前 | 修复后 |
|---|---|---|
| 49af6cnn | 5 个 | **8 个**（覆盖 6/6 DEX）|
| app.apk | 7 个 | **8 个**（5/5）|
| 抖音 | **0 个** | **5 个**（40/40）|
| 飞牛 | 1 个 | **2 个**（3/3）|

#### 顺带修正一处分类

`Google Play services` 与 `Firebase` 原本归在 `analytics`。它们是**一组**
API（地图 / 认证 / 推送 / Analytics），不是「一个分析 SDK」—— 实测
49af6cnn 里 `gms` 有 4,276 个类，归到 analytics 会让「分析 SDK」那一栏永远
排第一，盖住读者真正想看的 Adjust（211 个）。新增 `platform` 类别。

#### 判据与边界

- **阈值 20 条引用**：真打包进来的 SDK 是几百到几千，配置字符串里提一句的是个位数；
- **边界必须精确**：`L<prefix>/` 或 `L<prefix>;` —— 否则 `com/tencent/mm`
  会吃掉 `com/tencent/mmkv`（有测试钉住）；
- **info 级 + independentCapability**：这是清单，不是风险结论；
- **不提供出厂判定**：目录里没有单段前缀（会把整片包名卷进来），有测试守着。

#### 覆盖率

新增 `android.sdkInventory`：`covered` / `limit` 用**真正读到的 DEX 数**，
`complete` 要求「没有读不出、没有截断」。实测抖音 40/40、飞牛 3/3。

### 第五档：`Assets.car` 索引 —— 能列出图，但不提像素

测试 1,520 → **1,521**（`ipa_parser` 54 → **74**）。

#### 做了什么

新增 `parseAssetsCar`：解析 BOMStore 容器，把每个 `ISTC` 块读成
「rendition 名 + 宽高 + 像素格式 + 压缩方式 + 字节数」。

`IpaIconResolver` 的 `CFBundleIconName` 分支不再只说「需要一个解析器」——
现在**真的读一遍那个容器**，把「里面有什么」说出来：

```
the icon lives inside Assets.car: 3 image(s) with pixel data, but none is
named like AppIcon, ... The pixel data is LZFSE-compressed in any case,
so it could not be previewed without a decoder either
```

#### 明确的边界：不解码像素

测了 5 个系统 `Assets.car`：**一个 PNG/JPEG 都没有**，全是 ARGB/BGRA 原始像素
**再经 LZFSE 压缩**（`bvx2`）。1024×1024 图标未压缩 4,194,304 字节，
`SizeOnDisk` 只有 311,137（13.5:1）。

Dart 侧没有 LZFSE 实现，**所以这一档只交付索引**。要真正取图还需要
LZFSE 解码器（500–700 行）+ PNG 编码器（~200 行）——那是独立的一件事，
写了 `docs/notes/assets-car.md` 留档。

#### 四个实测踩过的坑（都写进了测试）

1. **端序混用**：`BOMStore` 头与块表是**大端**，`RATC` 与 `ISTC` 头是**小端**。
   按大端读 `RATC` 的版本字段会得到 285212672 / 4077060096。
2. **块表条目数不是 `indexOffset` 处的那个 u32**（读出 256，真实是头里的
   `blockCount`）。四种候选布局里只有 `delta=4, stride=8` 能自洽。
3. **4CC 反序存**：文件里 `BGRA` 表示 `ARGB`、`GA8 ` 读出来是 ` 8AG`。
4. **「空壳」rendition**：宽高齐全但块只有 334 字节、内容全 0
   （Music.app 有 5,694 个）。新增 `embedsPixels` 判据把它们与真图分开。

#### 期望值来源

**唯一的独立实现是 macOS 自带的 `/usr/bin/assetutil --info`**，输出 JSON 里有
`PixelWidth`/`PixelHeight`/`Encoding`/`SizeOnDisk`/`RenditionName` ——
正好覆盖本实现的每个字段。夹具 `test/fixtures/car/installer-progress.car`
是系统真实产物（18 KB、4 张图），README 里存了 assetutil 的原始输出。

逐条对照全部一致：`Gray` ↔ `GA8 `、`ARGB` ↔ `ARGB`、字节数逐字节相等。

### 第六档：LZFSE 解码 —— 把「不解码」这条边界推后

测试 1,521 → **1,525**（`ipa_parser` 74 → **98**，+24）。

#### 做了什么

上一档说「要真正取图还需要 LZFSE 解码器（500–700 行）+ PNG 编码器」。
这一档把它们写了，而且是**纯 Dart、零新依赖**：

| 文件 | 行数级 | 职责 |
|---|---|---|
| `packages/ipa_parser/lib/src/lzfse.dart` | ~600 | LZFSE 解码（`bvx2` / `bvx-` / `bvx$`） |
| `packages/ipa_parser/lib/src/png_encoder.dart` | ~200 | 扫描行 → PNG（zlib 走已有的 `package:archive`） |
| `packages/ipa_parser/lib/src/assets_car_extract.dart` | ~250 | 索引 → 解码 → 编 PNG 的整条链 |

`AssetsCarImage` 新增 `payloadOffset`：就是块内 `bvx2` 魔数的绝对偏移 ——
LZFSE 的流以这个魔数开头，从这儿读到块尾即可。

#### 正确性是怎么证明的

**不是「解出来看着像图」，是逐字节比对两个独立实现。**

`test/fixtures/lzfse/` 里 6 个夹具全部由 macOS 自带 `libcompression`
（`COMPRESSION_LZFSE`）**真实压缩**产出，同名 `.bin` 是压缩前原文。
所以「解码 `.lzfse` 得到 `.bin`」这条断言，等价于说
**我们的纯 Dart 实现与 Apple 自己的实现逐字节一致**。

覆盖的路径是刻意挑的：`empty`（只有结束块）、`zeros`（54:1，M 值取到上限
2359）、`incompressible`（走 `bvx-` 未压缩路径，输出比输入还大）、
`pixel-like`（渐变 + 噪声的类 BGRA）、`multi-block`（95 KB，**跨块且回溯跨块**）。

再往上还有一层：同一套解码器解过 `Chess.app` 的 1024×1024 图标
（3 个 LZFSE 块、**2,086,192 字节**），并与 Apple 开源参考实现
（[lzfse](https://github.com/lzfse/lzfse) 编成的 CLI）的输出比对 ——
**IDENTICAL**。那个样本 2 MB，不适合入库。

#### 最贵的一个 bug：回溯可以跨块

我最初按「一个块一个输出缓冲区」写，块内偏移自己算自己的。小夹具全绿，
一到真实图标就崩在第二块：

```
L=4 D=12339 at dst_off=1805271     ← 第一块才 1.0 MB 左右
```

`D=12339` 指向的是**上一块**已经解出来的字节。LZFSE 的匹配距离是整个
输出流的距离，不是块内距离。改成一块共享输出缓冲区、`dst` 用全流偏移之后
才逐字节对上。

这个 bug 的形状值得记住：**「小样本全绿」在这里不是覆盖率不足，是结构不对**。
夹具里 `multi-block.bin` 原本就是这样才被加进去的 —— 单块样本永远碰不到它。

#### 两个格式事实（都写进了 `test/fixtures/lzfse/README.md`）

1. **`packed_fields` 在偏移 8**（`u32 magic` + `u32 n_raw_bytes` 之后，结构体是
   packed）。按 12 算会读出 `header_size=1095911234` 这种值 —— 用
   「`header_size + litpay + lmdpay` 必须等于块长」这条约束反解才确认。
2. **`bvx$` 只有 4 字节**，没有附加的长度字段。把它当 8 字节会让所有末尾块的
   对齐判断错位。

顺带一个和 `Assets.car` 无关的结论：**FSE 频率表是在流里的**，不是外挂的
参数。这一点没有文档可查，是从 `litpay` 的消耗量对齐反推出来的。

#### 通道顺序不是猜的，是 CoreGraphics 说的

`ARGB`（4CC 反转后）对应内存字节 `B,G,R,A`。让 CoreGraphics 自己解释：
用 `kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little` 从 4 个已知
字节 `[10,20,30,255]` 构造 `CGImage`，再画进标准 RGBA 上下文，读回
`[30,20,10,255]` —— 所以 **byte0 = B**。`GA8 ` 同理：`[77,200]` 读回
`[77,77,77,200]`。

这种值**不能靠文档或直觉**：ARGB 这个名字按字面理解会得到相反的顺序，
而错了也「能出图」—— 只是红蓝互换，肉眼在多数图标上看不出来。

#### 说清楚的边界

**不是每个 rendition 的 payload 都是裸像素。** 实测 5 个系统 `Assets.car`：
部分块解码后长度正好等于 `W×H×bpp`（FindMy 里大量这种，`366×104 ARGB`
→ 152,256 字节），这类能直接出图；但**大图标常常不是** —— Chess 的
1024×1024 解出 2,086,192 字节，而 `1024×1024×4 = 4,194,304`。
那些 payload 里还有一层没搞清的封装（90% 是零、有约 1026 字节的周期结构）。

所以提取器对尺寸不匹配的渲染项**明确报 `pixel_size_mismatch`**，并写出
「解出多少 / 期望多少」。不猜、不截断、不拉伸。实测可提取比例：
`installer-progress.car` 2/3、FindMy 11/57。

**两个不支持的块类型是报出来的，不是猜出来的。** `bvx1`（v1 头）没有工具
产出、没有样本；`bvxn`（LZVN）在实测的 951 张真实光栅图里出现 **0** 次。
两者都抛带稳定 code 的异常（`block.unsupported_v1` / `block.unsupported_lzvn`），
而不是写一个没验证过的实现 —— **「能跑但结果是错的」比「明确说不支持」
糟糕得多**。

#### 顺带加的健壮性

解码器面对的是**不可信输入**（IPA 里的字节），所以测试里专门有这几条：

- 输出上限拦住伪造的 `n_raw_bytes`（声明的原始长度不可信）；
- 篡改频率表 → `block.bad_freq`，不做猜测；
- 截断的压缩块 → **抛异常**，而不是返回半截数据；
- 未知魔数 → `block.bad_magic`，并把魔数本身带出来。

### 第七档：`RENDITIONS` 键索引 —— 拿到资产名，并把大图标取出来

测试 1,525 → **1,529**（`ipa_parser` 98 → **112**，+14）。

#### 做了什么

两件事，第二件是意外收获：

1. **资产名**：解析 `RENDITIONS` 的键索引，把每张 rendition 归到资产名
   （`AppIcon` / `BrandMark`）下。这是 `CFBundleIconName` 真正指向的东西 ——
   之前的实现只能看 rendition 名里有没有 `appicon` 字样。
2. **图标真的能显示了**：`IpaIconResolver` 现在按声明的资产名**精确取图**，
   LZFSE 解码 + 编 PNG，作为可预览候选交给界面。

#### 格式（没有文档，三条都是反解出来的）

```
KEYFORMAT 块（"tmfk"，其余字段小端）
  0x08 u32 属性个数 N；0x0C 起 N × u32 属性编号

键签名 = 2 × N 字节：N 个 u16 小端字段，顺序与 KEYFORMAT 一致。
  每个 ISTC 块在**块表里**的前一块就是它自己的键，长度恰为 2N。
  字段 17（kCRThemeIdentifierName）= 资产名哈希。

名字表：一块字符串 + 紧随其后的稀疏键
  稀疏键 = u32 0 + u16 个数 M + M × (u16 属性编号, u16 值)，总长恰 6+4M
```

反解线索：稀疏键的 `03 00` 按大端是 768（不可能）、按小端是 3（字段数）；
`2N` 由「83 个容器里每一个 ISTC 的前一块长度都恰好是 2N」确认；
「前一块是它的键」是**块表顺序**，不是文件偏移顺序。

#### 验证：与 `assetutil` 逐条对齐，不是自证

- `assetutil --info` 的 `Key Format` 名字数组与解析出的编号数组**逐位对应**
  （8 / 11 / 12 / 14 / 17 项都见过），`NameIdentifier` 与键里 17 号字段
  **逐条相等**。
- **83 个容器、25,986 个 ISTC**：除 `PackedImage`（图集成员）
  外**零差异**（按 `(SizeOnDisk, 资产名)` 多重集比对）。
  7,500 个名字、16 位哈希**零碰撞**，但仍按可能碰撞处理（撞了报「不确定」）。
- 夹具 `test/fixtures/car/appicon-ios.car`（28 KB）是 **`actool` 真实编译**
  的 iOS 目录：3 个资产 + 1 个图集 + 2 个 `MultiSized` 空壳。README 里存了
  完整生成命令与 `assetutil` 原始输出。

#### 意外收获：上一轮所有 `pixel_size_mismatch` 的真因

上一轮把「Chess 的 1024 图标解出 2,086,192、期望 4,194,304」归因为
「payload 里还有一层没搞清的封装（90% 零 + 约 1026 字节周期）」。**那是错的。**

真实结构是：**一个 `ISTC` 块里的像素是若干段串接的 LZFSE 流**：

```
[KCBC 头 20B][bvx2 … bvx$][KCBC 头][bvx2 … bvx$]…[bvx2 … bvx$]
```

`actool` 的 1024 图标是 **4 个流**：3 × 1,396,736 + 4,096 = 4,194,304。
只解第一个流，自然「少了 2/3」。`KCBC` 头不是必需的（Chess 的块里流之间
只有 4 字节记录），所以实现是「解完一段，在有界窗口内找下一个流头」，
最终由**总字节数必须精确等于 W×H×bpp** 把关。

修后实测（84 个容器、3,244 张可尝试的图）：**1,428 张出图（44.0%）**，
其中 **191 张是多流的** —— 这 191 张在修复前必定失败。
真实样本：`bi-ying-0828.ipa` 的 1024 图标（507 KB）解出 4 MiB、
编成 458 KB PNG、**95 ms**；`actool` 夹具的 1024 图标 29 ms。

#### 又一处「输出看着正常但结论是错的」

`installer-progress.car` 里 739 字节的 `LowBatteryFlashing.png` 一直被当作
「空壳」的例子写进文档与测试。它其实有 `dmp2` 描述符
（`dmp2 04 01 0a 04 1e 00 48 00`，30×72 与 `ISTC` 声明一致）——
是 deepmap2 压过的真图。新增 `CarCompression.deepmap2`：**有像素，
但我们不解这个码**。改后该容器四张图全部「有像素」（3 张 LZFSE + 1 张
deepmap2），`placeholderOnly` 为空。

#### 边界（都报出来，不猜）

| 失败码 | 84 个容器的实测数量 |
|---|---:|
| `pixel_size_mismatch` | 1,335 |
| `unsupported_deepmap2` | 284 |
| `lzfse_block.unsupported_lzvn` | 109（**后续** chunk 是 LZVN；作为首流实测 0 次） |
| `unsupported_format` | 88 |

`pixel_size_mismatch` 已确认两种成因：payload 是 1 字节/像素（LaunchImage 类），
或解出的比预期**多**（Chess 某个 1024 图层 7,341,104、BrandMark 80×80 44,880）。
不截断、不拉伸、不猜 bpp —— 一张错的图标比「取不到」糟糕得多。

#### 界面侧的变化

`CFBundleIconName` 的「取不到」文案从「需要一个 RENDITIONS 解析器」变成了
可核对的事实：要么给出解码后的尺寸与耗时，要么列出容器里**实际有哪些资产**
并说明「没有叫这个名字的」。取不到时**绝不**改用别的资产 —— 规范的 5.3 一条
都没松。

### 第八档：索引色 —— 把最大的一块失败从「缺陷」改判成「判据错了」

测试 1,529 → **1,530**（`ipa_parser` 112 → **121**，+9）。
**出图率 44.0% → 50.6%**（3,244 张可尝试的图里 1,642 张成功）。

#### 1,335 张 `pixel_size_mismatch` 里最大的一类被解开了

上一档把这类记成「解出的比预期多或少的成因未明」。其中
**1 字节/像素**的 214 张其实是**索引色**：

```
"dmp2" | 04 01 0a 04 | u16 宽 | u16 本块行数 | u16 条目数 | u16 每条字节数
       | 条目数 × 每条字节数 的调色板（**BGRA**）
       | u32 紧随其后的流字节数
       | bvx2 …
```

**ISTC 的 `pixelFormat` 写着 `ARGB`，但落盘是每像素 1 字节的索引。**
那个字段描述的是「解码后的目标格式」，不是存储形态。照它算期望字节数 =
`w×h×4`，而实际解出 `w×h` —— 于是报「解出 2,740,500、期望 10,962,000」。
**那个「差 3/4」不是缺陷，是我的判据错了。**

#### 大字图会切块，每块带自己的调色板

```
LaunchImage 1125×2436（真实 iOS 包）:
  rows 0..931     252 entries
  rows 932..1863  240 entries
  rows 1864..2435 244 entries     932+932+572 = 2436 ✓
```

`actool` 按约 1–1.5 M 像素切条带。**每块一份独立调色板**，索引数据是拼接的。
用第一份套全图 → 932 行整片颜色错，而画面仍然「像一张图」。

#### 验证：三色 ground truth，不是「看起来对了」

夹具由 `actool` 编译、像素值由生成脚本决定：

| 夹具 | 结果 |
|---|---|
| `palette-single.car` 300×300 单块 | 上/中/下 1/3 = 红/绿/蓝，**逐像素相等** |
| `palette-banded.car` 1500×1000 两块 | 块 1 有 3 条调色板、块 2 只有 **1** 条；边界 y=699 行平均色差 **0.00** |

第二条是关键判据：块 2 的单色索引若套块 1 的调色板会变成红色，而它应该是蓝。
0.00 的差值说明「按块换板」是必须且正确的。

真实样本：`bi-ying-0828.ipa` 的启动图（1125×2436）→ 2,740,500 索引 →
1.5 MB PNG、**303 ms**；块边界 y=932 / 1864 的行间色差 7.89 / 16.85，
都在全图 p99（30.65）内，**没有台阶**。

#### 调色板条目是 BGRA —— 又一次「名字骗人」

`ARGB` 这个名字按字面理解是反的。调色板同理：三色图里索引 0 落在图像**右侧
的蓝色区**，而调色板[0] 是 `ff 00 00 ff` —— 只有按 **BGRA** 读才是蓝。
与 §第六那条 CoreGraphics 结论是同一个规则。

#### 误报面：零

全量 84 个容器里「解出字节数 == 像素数」的块共 **214** 个，
**全部 214 个**都带完整调色板，没有一个是「真灰度」。判据零误报。

双重闸门仍然保留：解析阶段要求结构自洽（参数、宽、条目数 ∈ 1..256、
stride ∈ {3,4}、**各行数之和必须等于 ISTC 高度**，否则整体放弃这套调色板）；
映射阶段要求索引 < 该块条目数，越界报 `palette_index_overflow` 而**不**截断到 0 号色。

#### 还没做

`7 字节/像素`（ARGB）与 `3 字节/像素`（GA8）的那一批仍是**另一套多层结构**
（模式 `02`）。实测平面 0 常为全 255（alpha），其余平面的内容与可见图像对不上。
没有把握就不做 —— 那类数据硬解很容易得到「看起来像图但颜色错」的结果。

### 第九档：模式 0x02/0x03 —— 查清了事实，但**决定不实现**

测试 1,530 → **1,531**（`ipa_parser` 121 → **125**）。出图率不变（50.6%）。
这一档交付的**不是新能力，而是准确的诊断**。

#### 先量清楚，再决定

3,244 张可尝试的图里剩 1,602 张失败，按 `dmp2` 描述符的模式字节分类：

| 模式 | 张数 | 解出字节 / 像素 |
|---|---:|---|
| `0x02` | 1,089 | ARGB 4 → **7.00**；GA8 2 → **3.00** |
| `0x03` | 160 | 同上 |
| `0x04` 但无流 | 114 | 0（图集存根） |
| 无描述符 + LZVN | 109 | — |

并确认了**两种模式的描述符字段含义不同**——这是个容易读错的地方：

```
模式 04: "dmp2" | 04 01 0a 04 | w | 本块行数 | 调色板条目数 | 每条字节数
模式 02: "dmp2" | 02 01 0a 04 | w | 高       | 流字节数     | 0
```

模式 02 的字段 3 是**流字节数**（300×300 的样本里 36,378 = 块长 36,714 − 336）。

#### 试过四种探测，都不成立

用 `actool` 造 ground truth（像素值由脚本决定）：

1. **平面切分**：plane0 恒 255、plane1 只有首行非零 —— 与已知内容对不上；
2. **确定性噪声图**：输出仍是绝大部分常量（55 种取值 / 630K 字节）；
3. **逐通道渐变**：R/G/B 单独线性渐变，**没有任何平面出现 ramp**；
4. **指纹搜索**：用已知像素的字节序列在 630,304 字节里搜四种通道顺序 ——
   **全部 0 命中**。

第 4 条是决定性的：解出的字节里**不存在任何顺序的原始像素**，说明它经过了
真正的变换编码。没有文档、样本又不足以反解 —— 硬写只会得到
「看起来像图但颜色错」且**毫无报错**的结果。这正是本轮前两次被推翻的
判定（空壳、判据错了）的同一种失败模式。

#### 因此改的是诊断，不是解码器

改前这些全部落到 `pixel_size_mismatch`，文案是
「decoded 630,304 bytes but 300x300 x 4 channels needs 360,000」——
**读者会以为文件损坏**。改后：

| 情形 | 失败码 | 文案要点 |
|---|---|---|
| 模式 02 / 03 | `deepmap2_variant` | 带模式号 + 实测「每像素 7.00 字节」 |
| 模式 04 但无流 | `no_stream_data` | 图集存根，像素在 `ZZZZPackedAsset-*` |
| 纯 deepmap2 | `unsupported_deepmap2` | 泛指 |

新增 `AssetsCarImage.deepMapMode` 与 `isUndecodedDeepMapVariant`，
把「能力边界」与「数据缺陷」在类型层面分开。

#### 顺带确证：图集能解

小图被 `actool` 打包成 `ZZZZPackedAsset-*` 图集，成员自己的 ISTC 只有
330 字节存根。**图集块本身是模式 04 索引色，能正常出图** ——
新夹具 `deepmap2-atlas.car` 解出的 PNG 里只有生成时的 4 种纯色 + 透明填充，
一条不多。这也给索引色路径补了一个**真实图集**的 ground truth。

## 2.4.13 — 2026-10-18

> 阶段 A **收尾** + 阶段 B（六项）。两件事最重要：一是推翻了自己上一轮的结论
> ——「有界解压」当时并不是真的有界；二是给四条此前零测试的路径补上了安全网。
> 取证见 `docs/plans/V2.4.12_PHASE_A_PROGRESS.md` §10–§14。

### 安全修复

- **有界解压现在才是真的有界（推翻 2.4.12 的结论）。**
  `ZipFile.decompress(OutputStream)` 底下是
  `ChunkedConversionSink.withCallback`，它**先把解压结果全部攒起来**再交给
  回调 —— 2.4.12 只挡住了「我们保留多少」，没挡住「解压器分配多少」。
  实测（全零条目、CD 谎报 1024 字节）：256 MiB 条目 / 1 MiB 上限时
  **ΔRSS 72 MiB、耗时 29 ms**，内存随条目大小涨。改为自己按 1 KiB 喂输入给
  `ZLibCodec(raw: true)` + 自定义 `Sink`，同一场景 **ΔRSS 16 KiB、0 ms**。
  新增 `bounded_read_memory_test.dart` 按 ΔRSS 断言（退回旧实现即红）。
- **`readEntryPrefix` 曾返回 0 字节。** zlib 会把一大块输出一次交过来，
  旧实现「超限就整块丢掉」，于是「只读 4 KiB」得到空内容。下游
  `HardeningScanner._readHeader` 因此对**每一个 DEX** 都记「entry could not be
  read」—— 真实样本上凭空多出 55 条加固线索，而文档里那个「29 ms」其实是
  「什么都没读」换来的。现在「填满到 cap 再抛」：抖音 55 DEX 加固扫描 41 ms、
  4 条线索、**0 误报**。
- **`writeStream` 整条物化**：STORE 条目走 `writeBytes(stream.toUint8List())`，
  一次性复制整条，上限完全没拦住。改 64 KiB 分块。
- **新增完整性闸**：产出**少于**声明值 = 截断 → 按 `corrupt` 拒绝。把中央目录的
  `compressedSize` 改小一半时 `archive` 不报错、只是提前结束 —— 「半截内容」
  与「完整内容」在调用方看来一模一样。只判「少」不判「多」（加固包会故意报小）。
- **IPA 侧还有 7 处无界读取**（2.4.12 的文档写「已经没有了」，是错的）：
  Info.plist、`PrivacyInfo.xcprivacy`、图标、证书链、描述文件、`_readEntry`、
  解包落盘，全部改 `readEntryBounded`；`IpaAnalysisReader.analyze` 现在持有一个
  会话账本（此前 `CodeResources` 每次调用自建账本，等于每条目重新领一份配额）。
- **超限被拒时说清原因**：`ApkReader.budgetFailure` / `ZipHelper.lastBudgetViolation`
  → `DetailRenderer.openFailure(..., detail:)`，摘要之外多一行
  「条目 / 阶段 / 观察字节数 / 上限」。文案改成「未解析任何内容，签名状态未知
  —— 这既不是签名验证失败，也不代表已确认恶意」（6 个语言包）。
- **ToolDownloader**：临时目录每次下载都泄漏（建了从不删）；下载把整个归档攒进
  内存再落盘；`Content-Length` 不符不报错（留半截归档）；302 到别的主机静默跟随。
  全部修掉，并补 15 条离线测试（校验和挡住解包 / 404 / 截断 / 协议白名单）。
- **XapkInstaller**：manifest 重复列同一个分包 → 同一路径传给
  `adb install-multiple` 两次 → adb 报错。改为按出现顺序去重，并补 8 条
  调用路径测试（越界条目、取消、同名碰撞、符号链接条目）。
- **JSON 报告曾把三态压成一个 `null`**：`absent` / `failed` / `wrongType` /
  `notRequested` 在 JSON 里全是 `null`，下游无从区分。新增 `fieldStatus`
  （逐字段 status / source / diagnostic），`reportSchemaVersion` 4 → 5。
- **Markdown 报告里权限读失败时整段消失**：`wrongType` 时一个字都没有，
  读者只会以为「这个应用没声明任何权限」。现在没读到就输出一行状态。

### 新增检测

- **`IOS-USAGE-WITHOUT-API`**（info / unknown）：Info.plist 声明了
  `NSPhotoLibrary*` / `NSCamera*` 用途说明，但扫描范围内找不到对应 API 线索 ——
  抓**过度声明**。三条边界：系统选择器（`PHPickerViewController` /
  `PhotosPicker`）算「有实现」；没读到可执行文件不判；**扫描被 16 MiB 预算截断
  不判**（实测 `sun_signed.ipa` 主可执行文件 45 MB，`AVCapture` 在 16 MB 之后，
  不排除截断就会误报）。
- **`SecurityFinding.dataTransform`**：数据流三段（来源 / 中间处理 / 去向）里的
  中间跳，机器可读定位（方法完整签名）。`ANDROID-RULE-C` 在「同一方法体」分支
  填那个方法，整包层面留 `null`（不编造）。报告与发现项卡片都显示三段，
  标签走 i18n（此前是硬编码的 `Source:` / `Sink:`）。

### 质量

- 测试 **1,241 → 1,303**（阶段 A 收尾 +62）。四条此前零测试的路径补上安全网：
  `tool_downloader`、`xapk_installer` 的调用路径、`security_finding_card`、
  `bounded_read` 的内存维度。
- 真实样本回归：抖音 343 MB（55/55 DEX，端到端 **13.5 s**）、
  `49af6cnn-1018.apk`（零填充清单仍可解析）、`sun_signed.ipa`（静态解析
  **222.6 ms**，27 个嵌套 bundle）。
- **仍未验证**：界面目视（本机构建不了任何平台产物）、真实 XAPK 样本、
  联网下载、Windows / Linux。

## 2.4.12 — 2026-10-18

> **⚠️ 本条的「没有任何 `file.content` 调用点」与「峰值内存受预算约束」两句
> 在 2.4.13 被推翻**：IPA 侧当时仍有 7 处无界读取，且解压器会把整条条目
> 物化。详见 2.4.13。

> 阶段 A：**实际解压量限制**。落实 V2.4.11 记为遗留的那一半 —— 峰值内存不再
> 由攻击者决定。取证见 `docs/plans/V2.4.12_PHASE_A_PROGRESS.md`。

### 安全修复

- **解压改成真正的逐块有界。** V2.4.11 只做到「解压完再比长度」，峰值内存
  仍不受限；当时记录的「现有归档库不支持有界流式输出」**是错的** —— 我读的是
  pub.dev 的 `archive 3.6.1`，而本项目实际用的是 git 依赖（`ref cb3a07c`），
  后者有 `ZipFile.decompress(OutputStream)`，是流式的。
  现在给它喂一个**带上限的 `OutputStream`**，超限时在写那一块时抛异常，
  zlib 就地停下。实测（5 MiB 条目、上限 1 MiB）：在 `observed = 1,067,098`
  处抛出，**已产出 1,001,562 字节就中止**，从未物化 5 MiB。
- **三道闸**：声明解压大小 → 声明压缩大小 → **真实产出**。
  单条目 256 MiB / 压缩 512 MiB；一次流程真实产出 1 GiB / 压缩 2 GiB。
- **共享预算**：`BoundedReadLedger` 由一次 `open` 持有一个，嵌套归档共用 ——
  子归档拿不到完整独立配额。
- **消灭了四处无上限的 `file.content`**：`ApkReader.readFile` 之外的
  manifest / arsc、`HardeningScanner._readHeader`（为了看 8 字节把整条 DEX
  解压一遍，343 MB 包实测 30ms → 896ms）、iOS 的 `CodeResources`、
  以及 `ZipGuard.extractToDirectory`（工具下载解包落盘）。
  现在 `lib/` 与两个解析器里**没有任何 `file.content` 调用点**。
- **诊断可追溯**：`BoundedReadFailure{entry, stage, observedBytes, limitBytes}`，
  日志形如 `classes.dex: stopped at inflate after 1067098 bytes (limit 1048576)`。

### 性能

343 MB 样本：读取全部 DEX 916 → 1239 ms（逐块流式的代价）；加固线索扫描
30 → **29 ms**（`_readHeader` 改前缀读取后从 896 ms 回落）；
端到端 13.49 → **13.71 s（+1.6%）**。

### 兼容性

- `49af6cnn-1018.apk`（72.3 MiB 零填充清单）仍能完整读出并解析 ——
  V2.4.10 的「不再仅因高压缩比拒绝」保住了。
- 抖音 55/55 DEX（437.2 MiB）、`sun_signed.ipa` 220/220 条目（81.3 MiB）
  全部正常，无一条被误拒。

## 2.4.11 — 2026-10-18

> 落实 2026-10-18 审计报告里的 **P1-1**（解压预算可被绕过）与 **P1-2**（加固
> 证据半中半英）。取证见 `docs/audit/APPINFOTOOL_COMPLETENESS_AUDIT_2026-10-18.md`
> 与 `docs/plans/V2.4.11_PROGRESS.md`。

### 安全修复（P1-1）

- **解压预算从「只看声明值」改成两道闸。** 审计实测：把 100 MiB 条目的中央
  目录 `uncompressedSize` 改成 1024，`ZipBudget.check` 会放行，而
  `readFile` 仍产出 104,857,600 字节（RSS +201 MiB）—— 因为
  `archive` 包在 IO 平台走 native zlib，**忽略声明尺寸**。
  新增 `ZipBudget.readEntry()`：
  1. **声明值超限 → 不解压就拒绝**；
  2. **实际产出超限 → 丢弃并拒绝**，日志里留下「声明 X 实际 Y」。
  接到三个读取点：`ApkReader.readFile`、`ZipHelper.readFileContent`、
  `ZipHelper.extractFile`（后者防的是「一个几 MB 的包写满磁盘」）。
  **已知局限（如实记录）**：峰值内存仍不受限 —— `archive` 的公开 API 不暴露
  条目的压缩字节，无法在解压过程中按字节中止。真正的解法是换库或自己解析
  local file header 接一个有上限的 `Sink`，见进度文档 §2.3。

### 修复（P1-2）

- **加固证据全部结构化，「覆盖不足」面板不再半中半英。** 此前是
  「容器/解析异常可能影响覆盖完整性：21 elements declare a non-standard
  attributeStart…」—— 中文前缀 + 英文正文。
  现在 `HardeningObservation` 带 `note`（稳定 code + 参数），
  `AxmlLayoutAnomalies.notes()` 产出 4 条，`containerAnomalies` 参数改成
  `List<AnalysisNote>`，**13 条加固/清单证据**各自有本地化模板（6 语言包）。
  实测 `49af6cnn-1018.apk`：诱饵条目、多 DEX 分片、清单布局异常全部显示中文。

### 测试

- `test/archive_open_test.dart`：新增「中央目录撒谎的条目会被拒绝」
  （构造 CD 声明 1024 / 实际 1 MiB 的样本）、「声明超限直接拒绝」、「正常条目
  不受影响」，共 20 条。
- `test/limitation_notes_test.dart`：新增「加固/清单结构异常的证据也是中文」
  与「缺参数时整条回退英文」。
- `test/security_integration_test.dart`：守卫清单补入 13 个新 code
  （四个语言包都能取到、不留占位符）。

## 2.4.10 — 2026-10-18

> 用户报「这个应用怎么解析不了」—— 提示「已拒绝打开：归档超出安全解压上限」。
> 查下来是**安全预算误伤了一类真实的加固包**。取证见
> `docs/plans/V2.4.10_PROGRESS.md`。

### 修复

- **不再按「压缩比」拒绝归档，只看绝对大小。** 样本 `49af6cnn-1018.apk`
  （`澳門新葡京` 的变种）把 `AndroidManifest.xml` 的字符串池**零填充到
  72.3 MiB**（真实 XML 只有末尾 35 KB），压缩比 205:1，于是整个包打不开 ——
  而这类包恰恰是本工具要分析的对象。

  **为什么不能只调阈值**：试过「把 100:1 提到 1000:1，只拒绝纯零填充」，
  行不通 —— 实测 `archive` 包的 deflate 对 17 MiB 纯零只给 **229:1**，
  与被填充的清单（205:1）**几乎一样**。压缩比区分不了「零填充的合法文件」
  和「零填充的炸弹」。

  真正决定风险的是**解压后占多少内存**，也就是两条绝对上限（单条目
  **256 MiB**、总量 **1 GiB**），它们一条都没动。修完后这个包 226ms 解析完成
  （`rich.x4xcirrv.f0dz01x3s5` / `澳門新葡京`，54 权限 / 86 组件 / 100 个诱饵条目）。
- **拒绝时能说清是哪一条了**。原来只有一句「归档超出安全解压上限」，
  排查时毫无帮助。`ZipBudget.check` 现在返回结构化的
  `ZipBudgetViolation`（条目名 + 原因），异常消息里带上它。

## 2.4.9 — 2026-10-17

> 用户问「分析里的覆盖不足是什么原因导致的、能解决吗」，随后又指出 **IPA 侧
> 也有同样的问题**。逐条查下来：**分析结论没错，是这个面板的文案有缺陷**。
> 诊断与实测见 `docs/plans/V2.4.9_PROGRESS.md`。

### 修复

- **「DEX 扫描预算」那条说不出数字。** 它只拿到文件名，于是中文界面上是
  「classes.dex —— 该文件只扫描了部分内容」—— 扫了多少、一共多大、覆盖几成
  全都没有。`DexScanResult.skippedForBudget` 从一句拼好的英文改成结构化记录
  （`DexBudgetSkip`：名字 / 已扫字节 / 总字节 / 覆盖率），界面现在显示
  「只扫描了前 8388608 字节（文件共 17534446 字节，约 47%）」。
  覆盖率**向下取整且部分扫描绝不给 100%** —— 一个只比上限大 22 字节的 DEX
  用 `round()` 会算出 100%，而那恰恰是「未覆盖」的那一条。
- **中文句子里夹着成段的英文**（IPA 侧最明显）：`4 个可执行文件未参与扫描
  （Payload/…/App（bytes not retained (nested budget of 32 MiB reached)））`
  —— 括号里的原因是引擎侧的 `bytesFailure` 英文句子。未扫描清单现在**只列
  路径**；原因在详情页的嵌套清单与解析诊断里仍然能看到。
- **文案里带 `**`（Markdown 语法）**，而界面是纯 `Text` —— 星号原样显示。
  `security.limitation_notes` 里 **8 条（en/zh）/ 10 条（ja/ko）** 全部去掉，
  改用措辞表达强调。
- **一条说明里漏出了代码标识符**：`运行时证据（includesRuntimeEvidence）恒为
  false` 改成「因此不存在任何运行时证据」。**Android 与 iOS 两侧都有**，
  六个语言包全改。

### 说明

- 面板里另有 **5 条容器/解析异常**（诱饵条目、非标准 `attributeStart` /
  `attributeSize` / namespace chunk / 未知 chunk）—— 那是**加固包的特征**，
  正文是加固扫描器产出的英文证据。要本地化需要把加固证据也改成结构化数据
  （`code` + 参数），属下一轮的工作，本轮**未做**（见进度文档 §3）。
- **DEX 扫描预算没有上调**：实测加固包提到 32 MiB 只多 0 条线索，抖音从
  48→256 MiB 多 8 秒只多 3 条。更优方向是改扫 `string_ids` 字符串池，下一轮。

## 2.4.8 — 2026-10-17

> 用户提的五项界面问题 + 版本跟进。取证见 `docs/plans/V2.4.8_PROGRESS.md`。

### 修复

- **版本对比左侧槽位没有图标。** 根因是**生命周期**：`CurrentApkInfo.update/
  reset` 在换文件时会 `dispose()` 上一个 `ApkInfo`，而 `ApkInfo.dispose()`
  会把图标候选的 `ui.Image` 一起释放。`parsedFileCacheProvider` 里存的正是
  同一个实例 —— 于是**先解析的那个包**（左侧）图标消失，只有当前那个（右侧）
  还活着。新增 `parsedFileIconsProvider`：解析完成时给图标留一份
  `ui.Image.clone()` 副本（共享像素、各自计数，不受原对象 dispose 影响）。
  iOS 侧不受影响（图标是从 `IpaAnalysis` 的字节现解的），所以只有 Android
  需要这一份。`AppShell` 启动时必须读它一次 —— 否则进差异页才第一次建，
  那时两个包都已经被 dispose 过了。
- **分析页四个 Tab 的标题被逐字折断**（`uiMod` / `e 设备` / `类型`）。
  标题列宽度用的是设置里的 `title_width`，而滑块下限只有 40 —— 那个宽度下
  一个 16px 的中文标签连一个字都放不下。现在：宽度夹到 **96–200**（旧配置
  存 40 也按 96 排），标题**绝不换行**（`softWrap: false` + 省略号），完整
  标题交给 tooltip。

### 调整

- **详情卡片的标题统一成「淡色小字」**（`bodySmall` + hint 色），此前是
  16px 常规字重、与 14px 的值同色，扫一眼分不出哪个是标签。设置页的
  「标题宽度」预览改用**同一个样式函数**（此前它写死 16px，只是恰好与卡片
  一致）。
- **概览页「详细信息」不再重复 Hero 已经显示过的三项。** 文件名、版本、
  构建号在 Hero 上都有（应用名 / 包名 / `v1.4.1 (14102)` / 完整路径），
  网格再列一遍纯属占位。空出来的三格换成「Hero 上没有、但一眼想知道」的：
  **ABI、权限数、组件数**（iOS 侧是设备类型、可执行文件、嵌套包数）。
  计数类字段读不到时**不渲染**，不会显示成 0。
- **应用图标的尺寸与圆角全应用统一**（新增 `PackageIconMetrics`）。此前三处
  各写各的：概览页 92/76、分析页 Hero 卡片 **72 + 固定 16px 圆角**、版本对比
  48。现在一处定义、三处取用，圆角一律按边长 22.4% 算 —— 固定像素的圆角在
  改尺寸时不会跟着变。分析页的图标因此从 72 长到 **92**，与概览页一致。

## 2.4.7 — 2026-10-17

> 用户提的五项：侧边栏应用名与版本号的位置、详细信息项数、**大 APK 解析慢**、
> ICP 备案号、版本跟进。实测数字与取证见 `docs/plans/V2.4.7_PROGRESS.md`。

### 优化

- **大 APK 的解析速度：端到端 64.1 秒 → 13.5 秒（4.75×）。**
  实测样本 `抖音-v40.7.0.apk`（343 MB、55 个 DEX、4.7 万条目）。
  基线拆分后定位到**唯一的热点**：安全审计里的「方法引用与调用点遍历」一项
  就占 60.6 秒（92%），而它慢在**每个调用点都重新跑一遍 23 个标记的子串匹配**
  —— 287 万条 `method_ids` + **1586 万个调用点**，共 1870 万次匹配。

  两处改动（都**不改变任何结论**）：
  1. `invoke-*` 指令的操作数就是 `method_idx`，而它指向的正是刚看过的同一条
     `method_ids` 条目 —— 于是调用点**不必重新拼字符串、重新匹配**，按索引
     查表即可。60.6 → 12.9 秒。
  2. `matchCodeMarkers` 里 23 个标记中有 16 个的字面量既不含 `/` 也不含 `.`，
     而归一化只把 `/` 换成 `.` —— 对它们**比一次就够**，每个文本少跑 16 次
     子串搜索。12.9 → 10.5 秒。

- **ICP 备案号（`京ICP备16016397号-49A` 这种）会显示在分析页「概览 → 应用信息」
  里，没有的就不显示。** `AndroidManifest.xml` 里**没有**标准字段放它，各家
  写在各处，因此从 `resources.arsc` 的**字符串池**里扫（那是唯一不依赖各家
  实现的位置）。实测：抖音的池里有一条 `京ICP备16016397号-49A`，飞牛 /
  澳門上葡京 / 181 / 214 都没有 —— 后者界面上不出现这一行，而不是显示空值。
  **已知局限**：只覆盖字符串池，写在 DEX 里或运行时下发的看不到；也不做
  「备案号是否真实/过期」的合规判定。

### 调整

- **侧边栏：应用名回到 logo 右边，版本号回到左下角底栏。** V2.4.6 把两者都
  去掉了（理由：窗口标题栏上已经有应用名），用户要求放回来 —— 但副标题
  「应用包分析工具」仍然不显示（纯噪音，还占一行高度）。
- **概览页「详细信息」只显示 6 项**（此前最多 8 项）。选的是打开一个包时最常
  被复制走的那几项：文件名 / 版本 / 构建号 / 最低系统 / SHA-256，以及各自平台
  最有用的第 6 项（Android 是 targetSdk、iOS 是可执行文件名）。**去掉的是
  SHA-1 与 MD5** —— SHA-256 是现在的通用口径，另两个在分析页与导出的报告里
  仍然都在。少两项还让网格从 3 行变 2 行，把高度还给底部的「最近文件」。

## 2.4.6 — 2026-10-17

> 用户提的五项界面问题 + 版本跟进。取证与实测数字见
> `docs/plans/V2.4.6_PROGRESS.md`。

### 调整

- **侧边栏收窄：240 → 200px。** 导航项只有四个、标签最长两个字，240px 里
  近一半是空白，而右侧内容区为此少 40px。宽度抽成 `kSidebarWidth` 常量，
  免得「240」散落在注释与测试的换算里。
- **导航项「版本对比」→「对比」。** 窄栏里四字标题会把图标挤到贴边。页面
  正文的标题仍是「版本对比」—— 那里有足够的空间，也仍是它的正式名字。
- **侧边栏不再显示应用名与版本号**，窗口标题栏也不再带版本号
  （`AppInfoTool v2.4.5` → `AppInfoTool`）。同一件事此前在三个地方各说一遍，
  而版本号在设置页仍有一份。标题栏那一行三平台共用（`window_manager`），
  **Windows 一并生效**。
- **分析页「概览」：应用信息排到文件信息之前。** 用户打开一个包，第一眼要找
  的是「这是哪个应用、什么版本」，而不是「它在磁盘上的路径」——后者是排查时
  才需要的。Android 侧顺带补上「文件信息」分组标题（此前只有 iOS 有）。
- **应用信息卡显示 32 / 64 位。** 与概览页 Hero 共用同一份判定
  （`architectureLabelOf`，依据是 Mach-O 镜像的段位数 / 容器里的 ABI 名）。
  三种结果都要能出来：只 64 位、只 32 位、**两者都有**——最后一种是「这个包
  能不能装在老设备上」的答案。取不到时**不显示**，不猜。
- **重命名对话框统一成一份实现。** 概览页的 Hero 与分析页的「文件」行此前
  各写一个长得不一样的 `AlertDialog`（默认名规则、确认按钮、提示文案都不同），
  现在共用 `showRenameFileDialog`，版式与「导出报告」对话框对齐（标题带图标、
  上方一个只读的「当前文件」框、动作用取消 + 实心确认）。默认名逐级退化，
  取不到应用名时退回**原文件名**（此前会拼出 `--.apk`）。
- **版本对比的两侧槽位显示真实应用图标与平台标签。** 两个版本的包名常常长得
  极像（`xxx-1.4.1.apk` / `xxx-1.4.2.apk`），图标是分辨左右最快的一眼。

### 修复

- **侧边栏的紧凑模式（窗口 < 800px 时收成 64px）此前是死代码。** 判据用的是
  `LayoutBuilder` 的约束，而侧边栏是 `Row` 的非弹性子项、`Row` 在主轴不设
  上限 —— `constraints.maxWidth` 恒为 `Infinity`，`< 800` 永远为假（实测
  探针看到的是 `0.0<=w<=Infinity`）。改用 `MediaQuery` 的窗口宽度。
  当前最小窗口是 900px，因此**用户看不到差别**；修的是「写了却没生效」。
- **重命名校验改用与「打开文件」同一份判定**（`isSupportedPackagePath`）。
  此前手抄了一份 `.apk/.xapk/.apkm/.apks/.ipa` 清单，于是下载渠道加的
  `.apk.1` 后缀**能打开、却改不回去**。

## 2.4.5 — 2026-10-16

> 用户提的四项：Hero 区显示文件路径并支持重命名、解析速度优化、最近文件显示
> 真实应用图标与平台信息、版本号跟进。本文里的每个数字都是本机实测，
> 取证与复现命令见 `docs/plans/V2.4.5_PROGRESS.md`。
>
> **同时收进上一轮（V2.4.2）未提交的改动**：那轮是测试与国际化补齐，生产行为
> 零改动（只加了可见性注解与语言包），因此没有独立的版本号。它的可见成果是
> **日语 / 韩语从 279 键补到 726 键**（`coverage` / `diff` / `ios_info` /
> `security` 四组 447 键），此前这四组在日韩文下整段回退成英文。详见
> `docs/plans/V2.4.2_PROGRESS.md`。

### 新增

- **概览页 Hero 区直接显示文件路径，并可就地重命名。** 路径挂在「当前文件」
  那一行上（等宽字体、单行省略、悬停看全文），右侧是复制与重命名两个入口。
  重命名走与详情页同一套三级回退（就地改名 → 复制+删除 → 保存对话框）——
  macOS 下前两条会以 `EPERM` 失败，只有保存对话框能拿到目标路径的写权限。
  此前路径只出现在「详细信息」网格里，而网格在矮窗口下会**整块收起**：
  「这个包在磁盘上哪儿、我要改个名」这个最常见的诉求，恰好在最需要它的尺寸下
  看不见。现在它常驻，且**不占额外高度** —— 挂在已有那一行上，不是新开一行。
- **最近文件显示真实应用图标与平台信息。** 每个条目左边是 32px 的真实应用
  图标（解析成功那一刻顺手编码成 96px PNG 缓存下来，不是列表按需去开归档），
  右边是平台**文字**标签（Android / iOS）+ 体积 + 时间。此前只有一个 16px 的
  通用平台图标，平台靠认图标猜 —— 现在每个包图标各不相同，不写文字就分不出来。
  缓存缺失、被外部删除、或平台不支持缓存目录时，一律退回通用图标，不影响记录。

### 优化

- **解析速度：三种哈希改为三个 isolate 并行。** MD5 / SHA-1 / SHA-256 之间没有
  任何依赖，串行只是实现上的顺手。实测（`sun_signed.ipa`，40.5 MB，10 核）：
  单跑 192.9 / 221.5 / 292.2 ms，**串行 622.5 ms → 并行 272.8 ms（2.28×）**。
  代价是文件被读三遍，但三遍都命中页缓存，瓶颈本来是摘要的 CPU 计算而不是 IO。
- **图标候选收集的存在性判断从 `List.contains` 换成 `Set`。** 候选路径有几十个、
  条目列表动辄几千条，逐个比对是纯浪费。
- **`scanHardeningSignals()` 在成功路径上只算一次**（此前算两遍，每次都要遍历
  整张条目表）。

### 说明

- 上面三项优化只动了「重复计算」与「串行改并行」，**没有改任何解析语义**：
  哈希值用系统工具（`md5` / `shasum`）独立核对，小文件与大文件（跨分块、
  非分块整数倍）各一组。

## 2.4.1 — 2026-10-16

> 2.4.0 发布后用户报告的 3 项问题：导出报告全部失败、四个页面头部版式不一、
> 版本号跟进。根因与取证见 `docs/plans/V2.4.0_PROGRESS.md` §20。

### 修复

- **导出报告全部失败（`ENTITLEMENT_REQUIRED_WRITE`）。** 概览页与版本对比页的
  「导出报告」点下去只弹一句 `PlatformException(ENTITLEMENT_REQUIRED_WRITE, ...)`，
  **保存面板根本不出现**。根因不在 Dart 侧：`file_picker`(>=10) 的 macOS 端在弹
  面板**之前**就用 `SecTaskCopyValueForEntitlement` 检查
  `com.apple.security.files.user-selected.read-write`，值为 true 才继续。本应用
  刻意不开沙箱（重命名要在用户选中的文件旁边写文件，沙箱只授予那一个文件、不含
  它所在的目录），于是这个键从来没声明过 —— 而 user-selected 这一族授权在
  **非沙箱进程里是惰性的**：声明了不生效，不声明反而会被插件判成「没有权限」。
  两个 entitlements 文件补上该键（**不引入** `app-sandbox`，沙箱的开关只有它
  一个）。同一处检查也在 `pickFiles` 上，「打开文件」按钮本来也受影响。
  `test/macos_entitlements_test.dart` 解析 plist 钉住这两个键的取值，防止下次
  有人「顺手清理」掉它们而界面毫无征兆。
- **「用户取消保存」被报成「导出失败」。** 两个导出对话框各自把「面板返回
  null」与「写盘抛异常」混成一类处理，调用方只能靠 `null` / `true` / 异常对象
  三态去猜。弹面板 + 写盘收成一份 `ReportExporter`，结果做成**三态类型**
  （saved / cancelled / failed），取消不再报错；entitlement 类失败翻译成一句
  可操作的中文，而不是复述错误码。两个对话框原先各写一遍的实现随之删掉。

### 调整

- **四个页面共用同一个 `PageHeader`。** 此前四种做法：概览页没有页头（标题只在
  Hero 里显示当前包名）、分析页是 `AppBar` 里的标题 + 四个图标动作、版本对比页
  是页面内联的一个 `Row`、设置页是 `AppBar` 里一个孤立的标题。现在统一成
  **左边标题 + 副标题、右边操作**（就是版本对比页原来的做法），四页只差标题
  文字。分析页与设置页的 `AppBar` 一并去掉 —— 窗口拖动靠的是系统标题栏，
  Flutter 的 `AppBar` 并不提供 macOS 的拖动区，另两页本来就没有它。
- **概览页的三个动作（打开文件 / 查看详情 / 导出报告）移到页头右上角**，与版本
  对比页的「导出对比报告」同一个位置。原先它们竖排在 Hero 右侧，那一列比左侧
  文字列还高，Hero 因此多占约 56px。宽窗口用带文字的紧凑按钮，窄窗口只留图标
  （带 tooltip）—— 三个带文字的按钮在 660px 内容区里会把标题列挤到几十像素、
  标题一个字一行地竖排下去。
- **`PageHeader` 的标题与副标题各占一行**（窄窗口省略号截断）。副标题折行会把
  页头从 58px 撑到 78–98px，而概览页是固定一屏布局，多出来的每一像素都要从
  底部「最近文件」里扣。
- **概览页窄窗口的纵向间距收紧**（页头下 12→8、Hero 与统计之间 14→10、Hero
  内边距 18→16）：补上 58px 页头之后，最小窗口（内容区 660×600）正好差十几像素。

### 已知限制

- **本机无法构建 macOS 产物**（`flutter build macos` 在 SPM 解析那一步被沙箱
  拒绝，而且**退出码是 0**，只能靠产物时间戳判断成败）。三个平台的产物由 CI
  在打 tag 后构建 —— 本次的 entitlement 修复因此**只在 CI 产物上可验证**。

## 2.4.0 — 2026-10-16

> V2.4.0 的五个阶段（任务书与逐阶段取证见
> `docs/plans/V2.4.0_PROGRESS.md`）全部完成，另加三项计划外补强。
> 自 v2.3.7 起共 41 次提交；本地根测试 1067 通过 / 14 跳过，
> 四个 package 共 150 条；配真实样本后 1080 通过 / 1 跳过。

### 新增

- **版本对比（阶段 5，全新能力）。** 侧边栏新增「版本对比」页：选两个**已解析**的包，
  逐字段、逐集合地比较，三态呈现（新增 / 删除 / 变更）。字段级覆盖应用身份、
  SDK 区间、签名结论等 20 项，集合级覆盖权限、组件、原生符号、ABI、语言、
  屏幕密度、网络域名 / IP。可导出**独立的** Markdown 与 JSON 对比报告
  （两边的原始状态都带上，`hasChanges` 与「说不清」分开计数）。
  与单文件报告同一条原则：**机器 id 进 JSON，本地化名字进界面与 Markdown**。
- **iOS 签名材料加深（阶段 2）。** 新增解析 `CodeResources`（密封清单条目数）
  与 CMS 证书链的公开字段（条目数、证书、签名值、摘要）。仍**只做静态提取、
  不做验证** —— 与 `codesign` 的结论并列而不是合并，材料存在不等于签名有效。
- **iOS 隐私审计覆盖嵌套 Bundle（阶段 2）。** 用途说明审计原来只看主应用，
  现在嵌套 Bundle 的 `Info.plist` 与 Mach-O 也纳入，按 Bundle 汇总覆盖。
- **报告「技术摘要」段（阶段 4）。** 按八部分结构补齐，与既有各段并列。
- **报告 schema 升到 v4（阶段 4）。** `findings[]` 补 `messageCode` /
  `recommendationCode` / `relationshipCode` / `limitationCode`，`evidence[]` 补
  `detailCode` / `locationCode` —— 只增不改，老消费者忽略新字段即可。
- **证据可读化（阶段 4）。** 证据位置把类型描述符还原成类名、偏移标上单位，
  不再是一串 `Lcom/foo/bar;` 与 `+0x1a2b`。
- **覆盖维度名与全部发现项文案本地化（阶段 1.3 + B11）。** 15 个覆盖维度、
  33/33 条 Android/iOS 发现项、36 条结果级说明、以及关系的关联说明与局限
  全部改成「稳定 code + 英文回退」结构，中英日韩韩五语可用。
  「无法确认」与「低风险」不再混在一起。
- **解析诊断的本地化（第一批，计划外）。** 详情页「解析诊断」与报告里的
  诊断行，已迁移的 14 类改成中文框架 + 机器标识；**其中 4 条 `android.*`
  原先写的是中文**，英文 / 日文 / 韩文报告里会混进中文，现已改为英文回退。

### 修复

- **真实样本测试会因「目录里没有 APK」崩在 null-check 上**（阶段 1）。
  改为五种情况分别给出可理解的跳过原因，配 / 不配样本、只有 APK / 只有 IPA
  都能跑；CI 新增 job 执行包级测试与自包含夹具测试（实测 run#46 通过）。
- **UI 测试靠「把视口拉到 40000 高」让卡片进 widget 树**（阶段 1）——
  详情页是懒构建的 `ListView`，真实样本一长就失效。改为真实滚动定位。
- **覆盖率「受限」与「未覆盖」曾经显示成同一份绿色**（阶段 1）。
  覆盖度改为结构化输出（逐维度状态 + 覆盖量 + 说明），界面、Markdown、JSON
  读同一份数据。
- **Android 详情页一批字段读的是裸字段、用 `?? ""` 兜底**（阶段 1）——
  「文件里没有」与「我们没读到」在界面上长得一模一样，而结论相反。
  剩余 12 个字段改走统一模型，全库详情页 `?? ""` 归零。
- **`SetDiff` 把「我们没读到权限」算成「左边的权限全被删了」**（阶段 5.1
  自查发现并修正）。集合维度现在带 `comparable`，不可比时 `added`/`removed`
  一律为空 —— 与字段级刚立的「说不清不是差异」原本自相矛盾。
- **`tester.drag` 驱动不了满是 `SelectableText` 的详情页**（计划外）。
  触摸拖拽落在可选中的文本上时，文本选择的手势识别器赢得竞技场，列表一动不动；
  真实样本上的表现是「滚到 MD5 卡住，后面的 SHA-1 / SHA-256 永远看不到」。
  测试改为直接驱动 `ScrollPosition`（**产品代码未动**：桌面端 Flutter 默认
  不吃鼠标拖拽，滚轮与触控板走的是另一条通道）。
- **Android 包的签名结论写着「非 macOS」**（计划外）。`notChecked` 被映射到了
  iOS 专属的 codesign 文案，而它实际上只出现在 Android；改为平台中立措辞。
- **字段值的诊断说明是硬编码英文**（计划外）。`FieldValue` 补 `diagnosticCode`
  / `diagnosticArgs`，四处渲染收成一份实现；中文下现在是
  「aapt2 不报 maxSdkVersion」「设置里关闭了哈希计算」。

### 调整

- **Android 安全规则从硬编码 if 链抽成可配置规则表**（阶段 3），与 iOS 对齐；
  现有 finding 数量与等级不回归，有测试逐条驱动。
- **跨方法关联的措辞与置信度有测试钉住**（阶段 3）：「同方法内同现」与
  「跨方法」分开陈述，且**不因此抬高等级**。
- **Android 权限目录收口**（阶段 2）：版本条件说明、`EXPIRED` / `INERT` 状态、
  Android 15/16 的版本条件都在。
- **README / docs 标注过时**（阶段 1.6）：两个文档开头加「已过时」提示，
  不改正文；README 的功能清单补上「版本对比」。

### 已知限制

- **本机无法构建 macOS 产物**（`flutter build macos` 在 SPM 解析那一步被
  沙箱拒绝，而且**退出码是 0**，只能靠产物时间戳判断成败）。三个平台的产物
  由 CI 在打 tag 后构建。
- **`AnalysisDiagnostic` 的诊断文案只迁了第一批**：57 类里还有 43 类是英文
  （其中 12 类的文案来自其他层，要改结构）。未迁移的照旧显示英文原文。
- **差异报告不含发现项差异**：只比较字段与集合。
- **版本对比没有真实的两版本样本**：样本目录里只有一个真实 APK 与一个 IPA，
  端到端只验证到「同一个包与它自己」。

## 2.3.1 — 2026-10-15

> 本轮由用户报告的 6 项问题驱动，实现与取证过程见
> `docs/audit/2026-10-15-overview-drop-and-ui-fixes.md`。

### 修复

- **概览页的「统计」与「最近文件」恒为空。** `RecentFilesManager.load()` 在
  列表为空时返回 `const []`，而 `add()` 紧接着对它做 `removeWhere` 去重 ——
  不可变列表直接抛 `UnsupportedError`。调用点写的是 `unawaited(...)`，
  异常被彻底吞掉，于是**全新安装后第一次分析成功就炸**，界面上表现为
  「统计永远是 0、最近文件永远是空的」，而日志里一行都没有。
  `test/` 下此前完全没有最近文件的测试，这个缺陷因此长期无人发现。
- **一次拖放触发两次解析。** `IndexedStack` 会构建并布局**所有**子页
  （只画选中的那个），概览页与分析页的 `DropTarget` 渲染盒完全重叠；
  而 `desktop_drop` 的通道是全局扇出的，每个 target 再各自判「在不在界内」，
  重叠的盒子全都判定为在界内。拖一个文件到概览页会同时触发概览页的
  `pendingOpenRequest` 和分析页自己的 `openApk`，同一个文件解析两遍。
  改为 `enable: Visibility.of(context)`，让不可见的那一页把 target 关掉。
- **拖拽高亮可能永远擦不掉。** 复位只依赖 `onDragExited`，而这个回调平台
  并不保证送达。改为把 `onDragUpdated` 当心跳，配 5 秒看门狗自愈。
- **孤儿解析任务不取消。** 切换文件时代际变化只 `break` 出事件循环，
  没有取消 worker —— 它会继续把整个解析做完（真样本上是几秒 CPU 与几十 MB
  内存），而结果只会被丢掉。iOS 与 Android 两侧都补上了取消。
- **解析还没出结果时误报平台。** `FileState.platform` 派生自已到位的解析
  结果（这是刻意的），但 Hero 区在平台未知时一律渲染成 `Android`、
  应用名为空时渲染成「未加载文件」。

### 调整

- **概览页 Hero 区可展示的信息从 3 项增至 13 项**，且每一项都有复制入口：
  四个状态卡片（平台 / 大小 / 签名 / 安全）的值可复制，另新增「详细信息」
  网格（文件名 / 文件路径 / 版本 / 构建号 / 最低系统或最低 SDK / 目标 SDK /
  可执行文件 / SHA-256 / SHA-1 / MD5），哈希的 tooltip 会显示完整值。
  网格按可用高度自适应并内部滚动，列数由可用宽度决定 —— 这一页是固定一屏
  布局，Hero 长高了必须有东西让位。
- **复制入口下沉到 `TitleValueLayout`（`copyable` 默认 true）**与新增的
  `CopyIconButton`，两个详情页因此自动一致。顺带清掉三处因此重复的
  复制按钮、与 Tab 名重复的分组标题，以及飘在 Hero 卡片外面的那个复制按钮。
- **设置页与另两页对齐**：顶栏不再用 `inversePrimary`（不再是一片紫色），
  卡片圆角 8 → 12，分组标题改用 `titleSmall` + w600。

### 工程

- 测试从 **873** 增至 **910**（1 项跳过）。新增 `recent_files_test.dart`（9 例）、
  `drop_target_ownership_test.dart`（8 例）、`overview_layout_test.dart`（8 例）。
  新增用例全部做过反向验证：把修复去掉、确认测试真的变红，再恢复。
- `main()` 装上 `FlutterError.onError` 与 `PlatformDispatcher.onError` 的
  日志兜底，只记日志、不改渲染行为 —— 让 `unawaited` 里抛出的异常留下痕迹。
- **macOS 应用在本机跑不起来**（`flutter build` 被系统级 `sandbox-exec`
  拒绝），本轮所有取证靠渲染快照与单元测试完成，真实拖放未能复现。

## 2.3.0 — 2026-10-15

> 本版本的实现依据是 `docs/audit/2026-10-15-v2.3-baseline-audit.md`（先审计、
> 再修改），验收结果见 `docs/audit/2026-10-15-v2.3-release-acceptance.md`。

### 新增：安全检测的三层取证

**DEX 结构级解析**（此前只有字符串扫描）

- **结构**：DEX 头部与六个 id 段的解析 + 边界校验（`file_size` / `header_size`
  / `endian_tag` / 段越界 / adler32 校验和）。结构不可信时「没发现线索」
  这个结论不再成立，会明确说出来。
- **方法引用**：`method_ids` / `type_ids` 的流式遍历。`method_ids` 的条目只可能
  来自字节码 invoke 指令、方法签名或方法句柄，**不会**来自字符串字面量 ——
  因此「代码引用了」与「字符串里提到了」从此分开陈述。
- **调用点**：`class_defs → class_data_item → code_item` 的指令遍历
  （含指令宽度表与 switch / fill-array-data 载荷识别），能回答「在哪个方法的
  哪个偏移调用」，并识别「同一方法内同时出现多个标记」。

**原生库符号**（此前只统计文件名）

- Android：ELF 头 / 节表 / `.dynsym` / `.symtab`，提取导入与导出符号。
- iOS：Mach-O `LC_SYMTAB`（`nlist_64`），fat 二进制的切片偏移按规范处理。
- 按**精确符号名**匹配导入符号（`system` / `popen` / `dlopen` / `ptrace` /
  `socket` …），并给出 p3 级发现项。措辞守住「有能力 ≠ 调用过」。

### 新增：资源表与归档边界

- **`uiMode`（夜间模式）**：`ResTable_config` 的偏移 29，只有 `0x20` 算夜间。
- **资源引用环检测**：显式栈 DFS（不用递归，资源表可有几十万条目）。
  实测 `aapt2` 会接受环状颜色别名，因此环只说明「这些资源解析不了」，
  **不**作为篡改证据。
- **归档边界**：单条目解压上限 256 MiB、跨多层累计预算（`ZipBudgetTracker`）、
  EOCD 条目数与实际条目数一致性。
- **分包一致性校验**：抽检包名与 `versionCode`，截断时如实报告抽检了多少。

### 新增：iOS 规则补齐

- **规则 A / B / E**（此前只有 C / D / F），与 Android 侧同构。
- **`UIBackgroundModes` / `CFBundleURLTypes`** 两个 Info.plist 字段。
- **按 Bundle 的扫描覆盖率**：扫描范围从主可执行文件扩到「主 + 全部嵌套
  可执行文件」，并输出「覆盖了 N 个中的 M 个」，未覆盖的逐条列出。

### 新增：结构化覆盖率与报告

- **`AnalysisCoverage`**：四态（已覆盖 / 部分覆盖 / 未覆盖 / 本次不适用）
  + 覆盖量与上限 + 说明。UI、Markdown、JSON 读**同一份**数据。
  `notApplicable` **不算缺口**（「本次不适用」与「没查到」结论相反）。
- **报告八部分**：新增「网络端点」一节（域名与 IP 分两组）。
- **JSON**：`coverage.entries` 结构化、新增 `network` 一级字段、
  `application.permissions`、`signatureSummary` 的平台详情。
  `reportSchemaVersion` 1 → 3。

### 修复

- **分包安装包（XAPK / APKM / APKS）此前完全不跑安全审计** —— 审计的唯一调用点
  在只被内置引擎使用的 worker 里，因此分包路径的 `securityResult` 恒为 `null`。
- **`ApkReader.structureAnomaly` 在生产路径上永远不会被设置**：EOCD 校验只写在
  `openBytes` 里，而内置引擎走的是流式 `open`。该防护此前等于不存在。
- **Android 侧从不传 `diagnostics`**：详情页的「解析诊断」卡片与导出报告里
  永远是空的。与 iOS 侧此前修过的是同一个缺陷。
- **`renderIcon` 的 XML 分支要求 aapt2 存在**，把「有 arsc 就能渲染」那条能力
  挡死了 —— 没装 aapt2 的机器上 XML 图标静默画不出来且不留说明。
- **Android 详情页字段状态与统一模型不一致**：`unsupported` / `failed` 被渲染成
  `-`，等于把「我们没读到」说成「文件里没有」。
- **JSON 报告的导出范围不生效**（「仅安全检测」只影响建议文件名）。
- `.gitignore` 的 `*.apk` 把测试夹具一起忽略：本地全绿、CI 找不到文件。

### 工程

- 测试从 **602** 增至 **873**（11 项因未设置 `APPINFOTOOL_SAMPLES` 跳过）。
- 新增 `test/acceptance_test.dart`（样本矩阵 / 夹具完整性 / 性能基线）与
  `test/readme_consistency_test.dart`（中英文 README 结构一致性）。
- 测试夹具全部由公开工具真实产出（`aapt2` / `javac`+`d8` / NDK `clang` /
  macOS `clang`），期望值取自 `aapt2 dump` / `dexdump` / `llvm-readelf` /
  `llvm-nm` / `otool` / `nm`。

## 2.2.0 — 2026-10-15

- 概览页改为一屏响应式布局。
- 修复概览页若干「点了没反应」的入口。
- 重写关于页与中英文 README。

## 2.1.0 — 2026-10-15

- Hero 区改为「当前文件状态面板」。
- 修复三处「点了没反应」。
- 导入文件后不解析、入口重复、界面未国际化。
- 全新应用标识。

## 2.0.1 — 2026-10-14

- 补齐最后几处未国际化的文案。
- 修复 CI 版本同步：只在打 tag 时运行（此前 main 推送会把 pubspec 的版本
  改写成 `main`，三个平台的构建全部失败）。

## 2.0.0 — 2026-10-14

- 全新界面：侧边栏导航、Tab 详情页与平台专属视觉。
- 应用名统一为 AppInfoTool。
- 修复 APK 重命名失败，并支持 IPA 重命名。


## 1.1.0 — 2026-10-14

### 新增：安全检测引擎（V1.1）

- **Android 权限审计**：解析 `AndroidManifest.xml` 中的全部权限声明，包括 `maxSdkVersion` 版本条件与 `uses-permission-sdk-23` 特殊权限，逐项对照规则目录定级（P0–P3 / INFO / UNKNOWN）。
- **DEX 字符串线索扫描**：从 `classes.dex` 中提取可打印 ASCII 字符串，匹配 21 类标记（OCR、截图、媒体读取、上传、网络库、后台任务、第三方 SDK 等），并提取域名与 IP 地址。支持单文件 8 MiB、总计 48 MiB 的预算截断，超限部分如实记入覆盖不足。
- **iOS 隐私审计**：读取 `Info.plist` 的用途说明键、`PrivacyInfo.xcprivacy` 隐私清单，并扫描主 Mach-O 可执行文件的 API 符号线索。区分 `PHPickerViewController`（系统照片选择器，不需完整授权）与 PhotoKit（完整照片库），避免误报。
- **关联分析与风险定级**：
  - 相册 + OCR → P2（可能）
  - 相册 + OCR + 上传 → P1（疑似数据链路，未证实流）
  - 明文流量 + 敏感线索 → P1
  - 后台任务 + 敏感数据 + 回传 → P1
  - 未发现上传特征时显式产出 INFO，并说明「这不表示应用不存在上传行为」
- **六语言界面**：安全检测卡片、设置开关、报告导出支持 `en` / `zh-CN` / `zh-HK` / `zh-TW` / `ja` / `ko`。
- **报告导出**：Markdown 报告新增「安全检测」章节；新增 JSON 结构化安全报告导出（含 `ruleId`、`severity`、`confidence`、`evidence`、`limitations`）。
- **设置开关**：「启用安全检测」默认开启，可随时关闭。

### 数据模型

- 新增平台中立 `SecurityFinding` / `SecurityAnalysisResult` / `SecuritySeverity` / `SecurityConfidence` 等模型（`analysis_model` 包，零依赖）。
- `PackageAnalysisResult` 新增 `security` 字段，`AnalysisBuilder` 双平台均支持挂载。

### 测试

- 新增 10 项安全模型测试、7 项 DEX 扫描器测试、19 项 Android 安全审计测试、15 项 iOS 隐私审计测试、10 项应用层集成测试。
- 全量测试 593 通过 / 11 跳过。

## 1.0.0 — 2026-04-01

### 初始发布

- Android 包解析：APK / XAPK / APKM / APKS，支持 aapt2 与内置 Dart 解析器双引擎。
- iOS 包解析：IPA，支持 Info.plist、Mach-O、签名材料静态提取、图标解码（含 Apple CgBI）。
- 文件哈希：MD5 / SHA-1 / SHA-256。
- 签名验证：Android（apksigner）、iOS（codesign，macOS 专属）。
- 加固线索检测：容器结构异常、DEX 头部、AXML 布局异常等。
- 报告导出：Markdown 格式分析报告。
