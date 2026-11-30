---
name: appinfotool-baseline-audit
description: Use when auditing the AppInfoTool repository itself — locating the parsing/security/SBOM/report pipeline, verifying claims against code and tests, or planning changes that must reuse existing engines. Not for analyzing an APK/IPA artifact.
---

# AppInfoTool 基线审计

版本：1.0.0（风险分类 1.0.0，报告 schema 16）

## 适用场景

- 接手 AppInfoTool，需要先弄清「哪一块已经实现、哪一块只是文档」。
- 用户问「这个功能做完了吗」「还缺什么」。
- 准备改动解析器 / 安全规则 / 报告契约之前的只读盘点。
- 评审一次提交是否破坏既有证据链或契约。

**不适用**：分析具体 APK/IPA 包（用五个专项 Skill）。

## 输入要求

1. 仓库根目录（本仓库即工作目录）。
2. 可选：审计范围（子系统 / 目录 / 提交区间）。缺省是全部。
3. 只读工具：`git`、`rg`、`flutter`/`dart`（跑测试时需要）。

缺任何一项就按缺省执行，并在输出里写明假设；不得假设「代码里应该有」而跳过检索。

## 执行流程

1. **读入口，不读全景**：先看 `README.md` 的「项目结构」、`docs/architecture/APPINFOTOOL_V3_ANALYSIS_ARCHITECTURE.md`、
   `docs/product/APPINFOTOOL_V3_PROGRESS.md`，建立目录地图。
2. **按证据定位实现**：对每个待核实的能力，用 `rg` 找真实符号，例如
   - 安全规则：`packages/apk_parser/lib/src/security/android_security_rules.dart`、
     `packages/ipa_parser/lib/src/security/ios_crypto_theft_chain.dart`
   - 模型：`packages/analysis_model/lib/src/security_finding.dart`、`packages/analysis_model/lib/src/v3/`
   - 报告：`lib/utils/analysis_report.dart`、`packages/analysis_model/lib/src/report_schema.dart`
   - CLI：`packages/app_analysis/bin/appinfotool_cli.dart`
   - 界面：`lib/pages/info_page.dart`、`lib/widgets/`
3. **区分四种状态**：已实现且有测试 / 已实现无测试 / 只有模型 / 只有文档。找不到实现就写「未找到」，不写「应该已实现」。
4. **核对契约**：报告字段以 `docs/contracts/analysis-report-v16.schema.json` 为准；行为以测试为准。
5. **跑门禁**（若允许写操作之外只读命令）：`flutter analyze`、`flutter test test/`、`python3 -m unittest tool/skills/test_skills.py`。
6. **输出差距清单**：按「功能缺口 / 契约漂移 / 测试空缺 / 文档过时」四类，每条附文件路径与行号。

## 输出要求

```markdown
## 结论
<一句话：整体状态与最大风险>

## 证据矩阵
| 能力 | 状态 | 证据（路径:行） | 测试 |
|---|---|---|---|

## 缺口
- [P0/P1/P2] <缺口> — 影响 — 建议

## 未验证项
- <项> — 原因（无设备/无样本/需人工）
```

必须包含「未验证项」；没有就写「无」。

## 禁止行为

- 禁止把文档描述当成实现证据；必须打开文件确认符号存在。
- 禁止虚构路径、类名、字段名。
- 禁止为了「看起来完整」补写不存在的能力。
- 禁止修改代码或提交（本 Skill 只读）。
- 禁止跳过测试却断言「测试通过」。

## 失败处理

- 命令失败：保留原始错误输出，标明哪一步失败，后续结论降级为「未验证」。
- 仓库不是 AppInfoTool：立即停止，说明期望的入口文件缺失。
- 存在未提交改动：先报告 `git status`，再决定是否继续（不得擅自 stash/checkout）。

## 证据不足处理

- 只能读到部分文件（例如大文件截断）：在证据矩阵写「部分读取」，不推测剩余内容。
- 无网络/无法拉依赖：说明 `pub get` 未执行，测试结果标为「未运行」。

## 禁止推断

- 「有这个目录 ⇒ 功能已实现」不成立。
- 「测试文件存在 ⇒ 测试通过」不成立。
- 「CHANGELOG 写了 ⇒ 已发布」不成立。

## 验收条件

- 每个结论都有 `路径:行号` 或命令输出支撑。
- 四类缺口分类齐全（没有就写「无」）。
- 至少执行一次 `rg` 验证关键符号，并在输出里给出检索词。
- 自检：输出中出现的每个仓库路径都真实存在。
