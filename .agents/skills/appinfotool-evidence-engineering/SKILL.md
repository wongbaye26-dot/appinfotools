---
name: appinfotool-evidence-engineering
description: >
  Build and validate the evidence package that AI analysis consumes: select
  evidence by coverage and budget, keep stable Evidence IDs, redact secrets,
  split batches without losing references, and refuse to answer when evidence is
  insufficient. Use when designing or debugging AIEvidencePackage, token budgets,
  coverage semantics, or the evidence validator.
---

# 证据工程

## 触发条件

- 需要决定「给模型看什么」：证据筛选、预算、分批。
- Evidence ID 对不上、跨样本引用、引用缺失 Artifact。
- Coverage 为 failed/partial 时如何降级结论。

## 不适用场景

- 解析器本身缺字段（先修解析或如实标缺失）。
- 仅是某个风险规则判定（用 `appinfotool-ai-security-analysis`）。

## 前置检查

1. 确认样本已解析：`PackageAnalysisResult.security != null`。
2. 读 `packages/analysis_model/lib/src/security_finding.dart` 的 `SecurityEvidence`（`id`、`evidenceId`、`redactedValue`）。
3. 读 `packages/analysis_model/lib/src/analysis_coverage.dart` 的 `CoverageEntry.status`。
4. 读 `docs/ai-security/evidence-policy.md` 与 `privacy-policy.md`。

## 执行工作流

1. **收集**：Finding → Evidence → Artifact → LoadGraph，只收集与本次问题相关的节点。
2. **分配稳定 ID**：`SecurityEvidence.id` 为空的先补；导出包内 ID 必须与本地一致。
3. **脱敏**：`SecretMatch` 只带 `redactedValue` 与 `valueSha256`，明文永不进包。
4. **按覆盖度裁剪**：`failed`/`notScanned` 的维度降级为 UNKNOWN；`partial` 最高 SUSPECTED。
5. **预算**：按字符/估算 token 分批；单批超限先丢低强度证据，不丢 ID。
6. **本地校验**：引用必须存在、同一样本、确实发送过、Artifact 可解析。
7. **记录**：包版本、证据数、预算、丢弃原因写进任务记录。

## 输入要求

- 一次分析任务对应**一个**样本（双包对比是两个独立包，不得混证据）。
- 风险族与关注点（决定证据筛选）。

## 输出要求

- `AIEvidencePackage`：样本标识、覆盖度、证据列表（含 ID/来源/强度）、脱敏后的值、预算统计。
- 校验结果：通过 / 拒绝原因（逐条）。

## 禁止行为

- 禁止把完整 APK/IPA 或未脱敏密钥放进包。
- 禁止编造 Evidence ID 或引用不存在的 Artifact。
- 禁止在 Coverage 缺失时默认「没有问题」。

## 失败处理

- 包超预算：分批并记录丢弃项；不得静默截断。
- 校验失败：整包拒绝，返回具体违规项，不「修一修再发」。

## 测试和验收要求

- 单测覆盖：伪造 ID 被拒、跨样本引用被拒、未发送证据被拒、Artifact 缺失被拒。
- 预算测试：超限时确实丢弃且记录原因。

## References

- `references/evidence-schema.md`：字段与 ID 规则。
- `references/coverage-model.md`：状态语义与降级表。
- `references/redaction.md`：脱敏分级。
