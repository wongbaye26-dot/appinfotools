---
name: appinfotool-baseline-audit
description: >
  Audit the AppInfoTool repository itself before changing it: read the real Git
  baseline, map the parsing/security/SBOM/report pipeline, verify documentation
  claims against code and tests, and mark every requirement as existing, extend,
  new or blocked. Use when planning a release, judging completion, or looking for
  duplicate implementations. Not for analyzing an APK/IPA artifact.
---

# AppInfoTool 基线审计

## 触发条件

- 新版本开工前需要「现在到底有什么」。
- 文档与代码疑似不一致（测试数、schema 版本、已完成项）。
- 用户问「还差什么」「完成度多少」。

## 不适用场景

- 要分析某个 APK/IPA 的安全结论（那是运行时分析与本 Skill 无关）。
- 只是查一个文件/一个符号（直接 grep）。

## 前置检查

1. `git status --short`：不干净先说明，不把未提交改动当基线。
2. `git log --oneline -3`、`git tag --sort=-creatordate | head -5`。
3. `grep '^version:' pubspec.yaml`。
4. 读 `README.md`、`docs/audit/` 最近一份报告。

## 执行工作流

1. **基线**：分支、HEAD、tag、版本、工作区状态，全部贴原始输出。
2. **规模**：`find lib -name '*.dart'`、`wc -l`、测试文件数；分模块列行数。
3. **能力表**：逐项给出「能力 → 真实路径 → 测试证据」，无证据的不写「已具备」。
4. **缺口表**：区分「全缺」「半成品」「有但不可用」。
5. **重复实现**：同一职责出现两套的，列出两侧路径与差异。
6. **需求矩阵**：EXISTING / EXTEND / NEW / BLOCKED / NOT_APPLICABLE，每条落到路径。
7. **判定**：GO / CONDITIONAL GO / NO-GO，写明阻塞项与需决策项。

## 输入要求

- 审计范围（整个仓库 / 某模块 / 某条需求）。
- 判定标准（本版本验收条件）。

## 输出要求

- 报告落盘 `docs/audit/<版本>_BASELINE_AUDIT.md`。
- 每个结论带命令或代码路径；不确定的标「未验证」。
- 结论段落必须能独立阅读（不依赖对话上下文）。

## 禁止行为

- 禁止把 README 的自述当作证据。
- 禁止用「应该」「大概」代替实测。
- 禁止为凑完成度把半成品标成 EXISTING。

## 失败处理

- 命令失败：贴原始错误，说明是环境问题还是代码问题。
- 无法读取（匿名 API 401、权限不足）：标注「读不到，不等于不存在」。

## 测试和验收要求

- 报告引用的测试数必须来自真实 `dart test` / `flutter test` 输出。
- 关键判断至少两个独立证据（代码 + 测试，或代码 + 文档）。

## References

- `references/architecture-audit.md`：模块清单与「该看哪里」。
- `references/audit-report-template.md`：报告骨架。
- `docs/product/APPINFOTOOL_V3_PROGRESS.md`：阶段进度（会过时，需核对）。
