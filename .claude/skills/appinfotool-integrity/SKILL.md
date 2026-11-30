---
name: appinfotool-integrity
description: Use when assessing APK/IPA signature schemes, seal/CodeResources integrity, repackaging, packers or dynamic code loading. Signature change is evidence of modification, not proof of malware.
---

# 签名、完整性与动态加载分析

版本：1.0.0（风险族 `integrity_tampering`）

## 适用场景

- 「签名对不对」「是不是被二次打包」。
- 「v1 only / 无签名 / 证书变了」。
- 加固、壳、动态加载、`dlopen`、注入 dylib、越狱检测。
- 与官方基线证书/Team 比对。

**不适用**：证书本身的可信度评级（没有 PKI 校验链）；把加固等同恶意。

## 输入要求

1. 报告 JSON：`signatureSummary`、`findings`（`ANDROID-APK-SEAL-MISMATCH`、`ANDROID-UNSIGNED`、
   `ANDROID-V1-ONLY-SIGNING`、`ANDROID-PACKER`、`ANDROID-PAYLOAD-DROPPED`、
   `ANDROID-LOAD-GRAPH-DANGLING`、`IOS-REPACKAGED`、`IOS-ENCRYPTED-BINARY`、
   `IOS-INJECTED-DYLIB-LOADED`、`IOS-DANGLING-LOAD`、`IOS-BASELINE-MISMATCH`）。
2. 证书/指纹字段（`signatureSummary.certificates[]`）与 `security.loadGraph`。
3. 可选：官方基线（`docs/contracts/official-baseline-v1.schema.json`）。

## 执行流程

1. 先定签名状态：`verified` / `verificationFailed` / `toolUnavailable` / `unknown`。
   `toolUnavailable` 只能写「未验证」，不能写「签名无效」。
2. 看方案：`v1`/`v2`/`v3`/`v3.1`；`v1 only` 是降级证据（`ANDROID-V1-ONLY-SIGNING`），不是恶意。
3. 密封比对：`sealDigest` 不一致 → `ANDROID-APK-SEAL-MISMATCH`（字节级证据，可 `CONFIRMED`「被修改」）。
4. 重打包（iOS）：`IOS-REPACKAGED` 需 CodeResources 与二进制/资源不一致的证据；仅 Team 不同不算重打包。
5. 动态加载：`loadGraph` 的边目标不在包内 → `ANDROID-LOAD-GRAPH-DANGLING` / `IOS-DANGLING-LOAD`，
   这是「加载了包外代码」的能力证据；是否执行看调用点。
6. 加固/加密：`ANDROID-PACKER`、`IOS-ENCRYPTED-BINARY` 说明**分析受限**，不是风险加分；
   这类包的其他维度应降级为 `UNKNOWN`。

## 输出要求

```markdown
## 签名
| 方案 | 状态 | 证书主题 | SHA-256 | 证据 |
## 完整性
| 检查 | 结果 | 证据 ID |
## 结论
- CONFIRMED（仅限字节级不一致）/ SUSPECTED / CAPABILITY_ONLY / UNKNOWN
## 分析受限
- <加固/加密/缺工具> — 影响范围
```

## 禁止行为

- 禁止把「签名变化」写成「恶意篡改」；变化可能来自正常重签（企业分发、调试）。
- 禁止把「加固」写成「免杀/恶意」。
- 禁止在 `toolUnavailable` 时输出「签名无效」。
- 禁止用证书 CN 相似度判断同一开发者。
- 禁止跨版本比较时忽略重签策略。

## 失败处理

- 无 apksigner / 无 codesign 工具：`toolUnavailable`，只输出「未验证」。
- 证书解析失败：保留原始错误，结论 `UNKNOWN`。
- 基线未配置：写「无基线」，不写「与官方一致」。

## 证据不足处理

- 只有证书信息、没有密封摘要 → 完整性 `INSUFFICIENT`。
- 只有 `loadGraph` 悬空边、没有调用点 → `CAPABILITY_ONLY`。

## 禁止推断

- 签名不同 ≠ 被篡改。
- 有壳 ≠ 恶意。
- 悬空加载 ≠ 已加载恶意代码。

## 验收条件

- 签名状态四态之一明确写出；`toolUnavailable` 时不得出现「无效」。
- 每条 `CONFIRMED` 附字节级证据（sealDigest / CodeResources）。
- 加固包必须给出「其他维度降级」的说明。
