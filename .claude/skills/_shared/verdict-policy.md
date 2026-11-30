# 结论策略（Verdict Policy）

版本：1.0.0
实现对照：`packages/analysis_model/lib/src/security_finding.dart` 的
`SecurityConfidence`、`SecuritySeverity`、`SecurityDisposition`

## 1. 允许的结论词（只能用这些）

| 结论 | 含义 | 允许的置信度 |
|---|---|---|
| `CONFIRMED` | 同一可追踪路径上有字节级或指令级证据 | `confirmed` |
| `SUSPECTED` | 多个线索同现，但没有证实数据流向 | `suspected` |
| `CAPABILITY_ONLY` | 只发现能力（权限、SDK、OCR、网络客户端） | `independentCapability` |
| `INSUFFICIENT` | 有线索但无法定位/无法回溯到证据 | `unknown` |
| `UNKNOWN` | 解析受限（加固、加密、预算截断、样本缺失） | `unknown` |
| `NOT_OBSERVED` | 已检查且未命中（必须附覆盖为 full 的维度） | — |

禁止词：`malicious`、`virus`、`trojan`、`stealer`、`backdoor`、`窃取`、`木马`、`病毒`。
这些是**定性指控**，静态分析给不出；要写行为与证据，让读者自己判断。

## 2. 降级规则（必须执行）

1. 证据 ID 引用不到 → `INSUFFICIENT`。
2. `evidence` 为空 → 拒绝输出结论（不是降级）。
3. 覆盖维度非 `full` → 最多 `SUSPECTED`；若是「无法解析」类缺口 → `UNKNOWN`。
4. 只有权限/SDK/符号/字符串 → `CAPABILITY_ONLY`。
5. OCR + 相册 + 网络三者同现，但无同方法体调用点 → `SUSPECTED`，不得 `CONFIRMED`。
6. 钱包类应用：出现助记词/私钥处理 **默认不是盗取**，见 `crypto-theft` 技能的三问。

## 3. 误报处置

运行时的误报处置记录在 `lib/utils/disposition_store.dart`（`FindingDisposition`：
`accepted` / `false_positive` / `wont_fix`，按 `FindingFingerprint` 稳定指纹存）。
Skill 给出的结论必须尊重已有处置：标记为 `false_positive` 的指纹不得重新升级为 `CONFIRMED`，
只能改为「已有处置：误报」并说明依据。

## 4. 失败处理

- 报告读不到 / JSON 解析失败 → 输出 `INSUFFICIENT`，写清缺失的输入，不猜内容。
- 报告版本低于当前（`reportSchemaVersion < 16`）→ 先说明版本差异，再按可用字段分析。
- 夹具或样本目录不存在 → 写 `UNKNOWN` 并给出缺失路径，不伪造样本。
