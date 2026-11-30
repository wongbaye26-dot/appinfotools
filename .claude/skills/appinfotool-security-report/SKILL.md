---
name: appinfotool-security-report
description: >
  Produce and validate the AI security report: canonical JSON schema, severity and
  confidence enums, evidence references, per-family sections, and Markdown/HTML/JSON
  rendering. Use when adding report fields, rendering a report, or checking that a
  model output is acceptable for display.
---

# 安全报告

## 触发条件

- 新增/修改 AI 报告字段或分节。
- 渲染 Markdown/HTML/JSON 报告。
- 校验模型输出是否可展示。

## 不适用场景

- 已有的静态分析报告 schema v16（那是 `AnalysisReport`，不要混用）。
- 报告 UI 布局（属于 UI 阶段）。

## 前置检查

1. 读 `references/output-schema.json`（AI 报告契约）。
2. 读 `docs/ai-security/risk-taxonomy.md` 与 `confidence-policy.md`。
3. 确认所有结论带 Evidence ID，且没有明文密钥。

## 执行工作流

1. **组装**：metadata（样本、引擎版本、Provider、模型、时间）+ coverage + families + findings。
2. **校验**：本地校验器检查 schema、枚举、ID 存在性、必填 rationale。
3. **降级**：校验失败整份拒收，回退到「规则摘要 + 未 AI 分析」。
4. **渲染**：JSON 为唯一事实来源；Markdown/HTML 从 JSON 渲染，不各自判定。
5. **标注**：未覆盖维度、评估局限、AI 生成声明必须出现在报告顶部。

## 输入要求

- 通过校验的 AI 结果 + 本地分析摘要（coverage、证据数）。
- 语言（六语言之一）。

## 输出要求

- `aiReport` JSON（见 schema）+ 三种渲染。
- 顶部固定声明：`AI 生成，基于静态证据，不构成运行时分结论`。

## 禁止行为

- 禁止在报告里出现明文密钥。
- 禁止把 INSUFFICIENT 渲染成「无风险」。
- 禁止 Markdown/HTML 与 JSON 结论不一致。

## 失败处理

- schema 校验失败：展示错误与「原始输出（截断去敏）」，不渲染半成品。
- 渲染失败：回退纯文本，不丢数据。

## 测试和验收要求

- 黄金样例：一份通过校验的 JSON → 三渲染快照。
- 负向：缺 evidenceIds、非法 severity、伪造 ID 必须被拒。

## References

- `references/output-schema.json`
- `references/report-template.md`
- `references/acceptance-checklist.md`
