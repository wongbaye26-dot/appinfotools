---
name: appinfotool-package-diff
description: >
  Compare two packages of the same app and explain what changed with evidence:
  original APK vs hardened APK, or original IPA vs re-signed IPA. Use when
  classifying added permissions, components, SDKs, secrets, signature changes or
  newly introduced risk. Requires both sides analysed by the same engine version.
---

# 双包对比（原包 vs 加固/重签名）

## 触发条件

- 用户给出同一应用的旧包/新包，或原包/加固包、原包/重签名包。
- 需要判断「新增风险是不是这次改动引入的」。

## 不适用场景

- 只有一个包（单包分析用 `appinfotool-ai-security-analysis`）。
- 两个不同应用（跨应用比较没有意义）。

## 前置检查

1. 两个包都已解析，且 `analysisRun.engineVersion`、`rulesVersion` 一致。
2. 包名/版本确认（不同包名时先说明，不默认是同一应用）。
3. 差异字段来自 `lib/models/analysis/package_diff_adapter.dart`，不要另算一套。

## 执行工作流

1. **对齐维度**：版本、权限、组件、SDK/库、原生库、签名、secrets、安全发现。
2. **分类**：SIGNATURE（签名/完整性）、PACKING（加固/壳）、CAPABILITY（权限/组件）、SDK、SECRET、CONTENT（资源/字符串）。
3. **逐条归因**：每条差异写「旧值 → 新值 → 证据 ID（两侧）」。
4. **降级**：任一侧覆盖不足时标 UNKNOWN，不写「新增」。
5. **结论**：只描述变化与风险增量，不给「是否恶意」的终局判断。

## 输入要求

- 两个包路径 + 分析结果（同引擎版本）。
- 对比目的（加固检测 / 重签名检测 / 版本回归）。

## 输出要求

- `changes[]`：分类、字段、旧值、新值、两侧证据、置信度。
- `unresolved[]`：无法归因的项与原因。
- 顶部结论：一句话说明「主要变化是什么」。

## 禁止行为

- 禁止把「签名不同」直接写成「被篡改」。
- 禁止在任一侧解析失败时给「新增」结论。
- 禁止跨包名比较后仍称为同一应用。

## 失败处理

- 一侧解析失败：输出该侧 UNKNOWN，并列出失败诊断。
- 引擎版本不一致：拒绝给风险增量，只列字段差异。

## 测试和验收要求

- 夹具：原包/加固包、原包/重签名包各一对。
- 断言：签名变化被归类为 SIGNATURE 而非 CONTENT；加固特征进入 PACKING。

## References

- `references/android-diff-playbook.md`
- `references/ios-diff-playbook.md`
