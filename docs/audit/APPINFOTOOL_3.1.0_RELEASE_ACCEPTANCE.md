# AppInfoTool 3.1.0 发布验收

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
