# AppInfoTool 3.1.0 完成度审计

审计时间：2026-12-06（Asia/Bangkok）
基线：`main @ cfa5f7e`，`pubspec.yaml version: 3.1.0-rc.1`
方式：只读检查 Git/代码/测试/CI/文档；不修改任何功能代码。

## 1. 结论

| 维度 | 评分 | 判定 |
| --- | --- | --- |
| 功能完成度 | **92 / 100** | V3 十项功能 9.5/10；3.1.0 AI Analyst 约 85% |
| 工程质量 | **93 / 100** | 静态检查、格式、测试、契约、CI 全绿 |
| 交付就绪 | **70 / 100** | 代码可发；**已发布产物落后 4 个提交**，实机项未验 |

**总判定：代码层面 GO，发布层面 NO-GO（需重打 tag + 三平台实机）。**
当前 tag `v3.1.0-rc.1` 指向 `5b4e6db`，比 `main` 落后 4 个提交，用户下载到的
rc.1 不含图标修复、中文 AI 报告、动态库能力分析。

## 2. 可复现证据

| 项 | 结果 |
| --- | --- |
| `flutter analyze` | No issues found |
| `dart format --set-exit-if-changed lib test packages tool` | 0 changed（701 文件） |
| 根 `flutter test` | **2149 passed / 25 skipped** |
| 包测试 | analysis_model 209、apk_parser 325+2、ipa_parser 266、archive_safety 46、app_analysis 35、ai_provider 11、ai_evidence 14、ai_analysis 20 → **926 passed** |
| 合计 | **3075 passed / 27 skipped** |
| Skills 校验 | S01/S02/S03/S04/S09/S10 PASS；镜像一致；24 条单测 OK |
| CI | `cfa5f7e` / `a47eb38` / `2c2f29b` 运行均 success |
| 规模 | `lib/` 185 文件 / 99,963 行；`packages/` 267 文件 / 69,710 行；337 个测试文件 |
| 版本/tag | `3.1.0-rc.1`；tag `v3.1.0-rc.1` → `5b4e6db`（落后 HEAD 4 个提交） |
| 工作区 | 干净；`origin/main` 与本地一致（0/0） |

## 3. 模块完成度

### 3.1 解析引擎

| 能力 | 状态 | 证据 |
| --- | --- | --- |
| APK / 分包（XAPK/APKM/APKS）/ AAB / IPA | ✅ | 纯 Dart 解析器；AAB 权限/组件/compileSdk |
| 加固包（清单零填充、伪加密位、ARSC 错位） | ✅ | `1a1d0e8`、`b203141`；两用户样本实解析通过 |
| 图标选择（混淆资源名、无扩展名、低分辨率提示） | ✅ | 按本地文件头兜底、`FilterQuality.high` |
| 签名（v1/v2/v3/v3.1、iOS 材料/描述文件） | ✅ | 纯 Dart 读取；验签依赖 apksigner/codesign |
| DEX 调用图、敏感 API、动态库能力 | ✅ | 类级图 + `IOS-DYLIB-CRYPTO-CAPABILITY` |

### 3.2 安全与报告

| 能力 | 状态 | 备注 |
| --- | --- | --- |
| 六大风险族 Finding/Evidence/Artifact/LoadGraph/Coverage | ✅ | 规则 47/44 |
| 敏感信息（8 类、脱敏、查看需核对哈希） | ✅ | |
| SBOM（CycloneDX 1.5 / SPDX 2.3 / 漏洞收录） | ✅ | SPDX 无漏洞模型，明确不伪造 |
| 离线漏洞（Maven/npm/PyPI） | ✅ | CocoaPods 明确不做 |
| 报告 schema v16（MD/JSON/HTML） | ✅ | 契约 + 黄金样本 + 校验器 |
| 历史快照查看 | ✅ | schema v2 索引；只读 JSON |
| 许可证差异（F05 完成项） | ⛔ | `Component.licenses` 无人填，差异页无许可证数据 |

### 3.3 AI Security Analyst（3.1.0）

| 能力 | 状态 | 备注 |
| --- | --- | --- |
| Provider（OpenAI/DeepSeek/Gemini/通义/兼容） | ✅ | 零第三方依赖；重试/429/超时/取消 |
| Key 管理 | 🟡 | 只存内存，未接系统钥匙串（A06 PARTIAL） |
| 证据包 / 引用校验 / 脱敏 / 预算分批 | ✅ | 伪造、跨批、跨样本引用一律拒绝 |
| 单包研判 | ✅ | 拒绝策略、禁用定性词、契约校验 |
| 双包对比（Android 加固 / iOS 重签） | ✅ | 变更≠风险；两侧都要证据 |
| 设置 / 运行 / 结果视图 | ✅ | 六族、严重度、置信度、证据索引 |
| 任务与结果历史 | ⛔ | 未持久化，关闭对话框即丢（A20 PARTIAL） |
| AI 报告格式 | 🟡 | JSON/Markdown 有；**HTML 无** |
| 主报告含 AI 段落 | ⛔ | schema v16 无 AI 字段（A16 PARTIAL） |
| 中文报告 | ✅ | 提示词语言 + 本地化模板 + 证据摘要 |
| CLI `--ai` | ✅ | json/markdown、`--ai-lang`、退出码语义 |
| 7 个内置 Skills + 镜像 | ✅ | S01–S10 验证，CI 守门 |

## 4. 发现清单

### P0（阻塞发布）

1. **发布产物落后于代码**：tag `v3.1.0-rc.1` = `5b4e6db`，HEAD = `cfa5f7e`。
   落后 4 个提交：加固图标/ARSC 修复（`b203141`、`2c2f29b`）、中文 AI 报告
   （`a47eb38`）、动态库能力分析（`cfa5f7e`）。Release 里的三平台包**都没有**
   这几项；macOS 本地包（`fecad085…`）才是最新。

### P1（发布前应处理）

2. **Windows 闪退未实机复验**：根因与「超大/填充清单内存分配」同源，解析已修，
   但 Windows 上没有跑过修复后的构建。
3. **AI 结果无历史**：设置页与对话框都是一次性的；要复查必须重跑（花钱、花时间）。
4. **AI 报告缺 HTML**：任务书要求 Markdown/JSON/HTML，现只有前两种。
5. **主报告不含 AI 段落**：导出的「完整报告」里看不到 AI 研判，需要单独导出。
6. **真实模型端到端未验证**：所有 Provider 测试都是本机 mock；无真实 Key 的
   一次成功/失败调用记录。
7. **Key 未进系统钥匙串**：内存模式在桌面可用，但每次重启都要重输。

### P2（可排期）

8. **文档漂移**：`docs/product/APPINFOTOOL_V3_PROGRESS.md` 基线仍写
   `main @ d9e8b3c`；3.1.0 验收文档记 2151/21，实测 2149/25；README 的
   AI 章节只覆盖 CLI，未提 GUI 设置与结果视图。
9. **F05 许可证差异缺数据源**：差异页没有许可证行，因为没有任何 parser 填
   `Component.licenses`。
10. **iOS 实机未验**：安装、卸载、应用列表、真机签名校验都只有单测。
11. **无 AI 性能/成本基准**：证据 token 估算偏保守；没有真实请求的耗时与
    费用样本（任务书要求无价格不编造，这点做得对，但缺实测）。
12. **未公证 / Windows 未签名**：macOS ad-hoc，Windows 无 Authenticode。
13. **quye1 图标仍偏小**：包内最高 192 px、无 adaptive-icon，属包本身限制，
    已在 UI 用 high 过滤质量缓解，不算缺陷但会被用户当成模糊。

## 5. 建议顺序

1. 重打 `v3.1.0-rc.2`（含 `cfa5f7e`），CI 出三平台包 —— 半小时。
2. Windows 11 上用新包复验「打开 jczb/quye1 不闪退、图标正常」—— 需实机。
3. AI 历史（结果 + 证据包 + 时间戳）与「主报告 AI 段落」—— 半天到一天。
4. AI HTML 报告 + GUI 导出 HTML —— 半天。
5. 真实 Key 跑一次 DeepSeek，把请求/耗时/拒绝案例写进验收档案。
6. 系统钥匙串（macOS Keychain / Windows Credential Manager / Linux libsecret）。
7. 刷新 V3 进度表与 3.1.0 验收文档的数字，README 补 GUI AI 用法。

## 6. 未验证项（不得宣称）

- Windows / Linux 实机运行与文件关联、缩略图。
- iOS 真机安装/卸载/应用列表。
- 真实模型（任何一家）的端到端研判质量。
- macOS 公证、Windows 代码签名。
- 真实恶意样本；六大风险族的样本均为合成或公开正常应用。
