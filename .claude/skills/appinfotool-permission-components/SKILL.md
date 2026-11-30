---
name: appinfotool-permission-components
description: Use when analyzing Android permissions, protection levels, exported components, deep links or iOS usage descriptions in an APK/IPA report. Produces evidence-backed exposure findings and must not treat a declared permission as proof of behavior.
---

# 权限与组件暴露分析

版本：1.0.0（风险族 `permission_exposure`）

## 适用场景

- 「这个应用要这么多权限正常吗」「哪些权限是高危组合」。
- 「有没有导出组件 / 可被外部唤起的 Activity、Provider、Deep Link」。
- 「iOS 为什么没有相机权限说明」「用途描述与能力是否对不上」。
- 对比两个版本的权限/组件变化。

**不适用**：判断应用是否恶意（权限只是能力）；分析 SDK 行为（转 `appinfotool-sdk-privacy`）。

## 输入要求

1. 报告 JSON（schema 16）或 `flutter test` 夹具；至少包含 `findings`、`permissions`（CLI）或
   `security`、`coverage`。
2. 目标的 `AndroidManifest.xml` 解析结果或 iOS `Info.plist`（报告已内置；没有就标为缺口）。
3. 可选：基线版本报告（做 diff 时）。

## 执行流程

1. 先读 `coverage`：`manifest` 维度不是 `full` 时，所有结论最多 `SUSPECTED`。
2. 权限逐条过 `docs/notes/reference-permission-signature-spec.md` 的口径：
   - `protectionLevel` 位掩码（`normal`/`dangerous`/`signature`/`privileged`…）；
   - 是否受 SDK 门限限制（`maxSdkVersion`、API 33 细分权限）；
   - 未在 `PermissionCatalog` 里的权限，标 `UNCATEGORIZED`，不猜等级。
3. 组件暴露按 `ANDROID-EXPORTED-COMPONENT`、`ANDROID-PROVIDER-EXPOSED`、`ANDROID-DEEPLINK`
   的真实命中判断；没有 `intent-filter` 的导出组件仍是能力，不是漏洞。
4. 高危组合只按规则引擎已有组合（`ANDROID-PERMISSION-*` 系列）陈述；自造组合必须写明「本工具未内置该组合」。
5. iOS：`NS*UsageDescription` 存在只证明声明；缺声明但二进制引用了对应 API 才升级为
   `IOS-CAMERA-NO-USAGE` / `IOS-PHOTO-LIBRARY-NO-USAGE`。
6. 每条结论引用证据 ID，并核对其能在 `security.evidence[]` 解析（伪造/找不到 → `INSUFFICIENT`）。

## 输出要求

```markdown
## 权限概览
| 权限 | 风险 | protectionLevel | 依据 |
## 组件暴露
| 组件 | 类型 | exported | 入口 | 证据 |
## 结论
- CONFIRMED/SUSPECTED/CAPABILITY_ONLY/INSUFFICIENT/UNKNOWN + 证据 ID
## 未覆盖
- <维度> — 状态 — 影响
```

## 禁止行为

- 禁止把「申请了 CAMERA」写成「偷拍」。
- 禁止把 `protectionLevel=dangerous` 直接等同恶意；它只说明需要用户授权。
- 禁止跨平台套用：iOS 没有 protectionLevel。
- 禁止引用不存在的规则 ID；只写报告里真实出现的 `ruleId`。
- 禁止补全被混淆的组件名。

## 失败处理

- 清单解析失败（加固/畸形）：输出 `UNKNOWN`，列出 `parseFailureReason` 或诊断 `code`。
- 报告缺少 `permissions` 数组：从 `findings` 反推已声明的权限，并注明「来自发现项，非全量」。
- iOS 报告没有 `Info.plist`：标 `INSUFFICIENT`，不假设「没有声明」。

## 证据不足处理

- 只有权限清单、没有组件/调用证据 → 全部 `CAPABILITY_ONLY`。
- 组件导出但调用方未知 → 写「可被外部唤起」，不写「已被利用」。

## 禁止推断

- 权限数量多 ≠ 风险高；必须按敏感度与组合判断。
- `exported=true` ≠ 漏洞；要看是否有敏感操作与权限保护。
- 用途描述存在 ≠ 实际采集。

## 验收条件

- 每条结论都有 `ruleId` + 证据 ID + 覆盖状态。
- 至少给出一条「未覆盖/未验证」项（若确实全量覆盖，写「manifest 维度 full」并附证据）。
- 高危组合若引用规则，规则必须在报告 `findings[].ruleId` 里出现。
