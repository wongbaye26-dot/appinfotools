# 项目内置 Skills（AppInfoTool）

本目录是给 AI 编码 Agent 用的**项目级 Skill 包**，与 `lib/gen/strings*.g.dart` 里的
运行时提示词（若有）**分开管理**：Skill 只教 Agent 怎么读证据、怎么下结论，不复制一份判定逻辑。

## 目录

| 目录 | 用途 |
|---|---|
| `_shared/` | 证据规范、结论策略、风险分类映射、脱敏规则、平台差异、报告 schema |
| `appinfotool-baseline-audit/` | 仓库基线审计（只读） |
| `appinfotool-permission-components/` | 权限与组件暴露 |
| `appinfotool-sdk-privacy/` | 第三方 SDK 与隐私 |
| `appinfotool-secrets/` | 敏感信息（脱敏） |
| `appinfotool-dataflow-crypto/` | 数据外发与加密资产 |
| `appinfotool-integrity/` | 签名、完整性与动态加载 |

## 发现与调用

Claude Code 等工具从 `.claude/skills/*/SKILL.md` 读取 frontmatter（`name`、`description`）
并据此路由。本仓库用 `tool/skills/validate_skills.py` 模拟同一套发现规则，
CI 会在每次 push 时跑它和 `tool/skills/test_skills.py`。

## 版本

- 风险分类：`_shared/risk-taxonomy.json` 的 `version`（当前 1.0.0）
- 报告契约：`reportSchemaVersion`（当前 16）
- 修改分类、证据规范或报告结构时，必须同步本目录、`docs/skills/`（如存在）与 `CHANGELOG.md`。
