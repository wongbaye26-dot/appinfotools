# 证据规范（Evidence Contract）

版本：1.0.0（与 `risk-taxonomy.json` 同版本）
事实来源：`packages/analysis_model/lib/src/security_finding.dart`

## 1. 一条证据最少要有四个字段

| 字段 | 要求 | 反例 |
|---|---|---|
| `source` | 必须是 `SecurityEvidenceSource` 的枚举值 | 写 `"dynamic analysis"`（枚举里只有占位的 `runtime`，且本版本不产出） |
| `location` | 能照着找回原文：文件 + 节点/行，例如 `AndroidManifest.xml / manifest / uses-permission[@name=android.permission.CAMERA]` | `"代码里"`、`"某处"` |
| `detail` | 原文或**未改语义**的摘录；长文本可截断 | 把三处命中合并成一句概括 |
| `evidenceId` | 稳定 ID：`ev_` + 12 位十六进制（FNV-1a 派生），或显式 `id` | 手写 `ev_1`、`ev_demo`、随便编的字符串 |

`redactedValue` 是唯一允许出现的「值」字段，且只放脱敏结果（见 `redaction-rules.md`）。
`detail` 里不允许出现完整凭据、私钥、助记词。

## 2. 引用的硬规则

1. `SecurityFinding.evidence` 不得为空 —— 空列表代表「这条发现没有依据」，模型里不允许。
2. 文本里引用的证据 ID 必须能在**同一份报告**的 `security.evidence[]` 里找到。
3. 引用不到 → 这条结论作废，只能输出 `INSUFFICIENT`，不得降级成「疑似」继续写。
4. 不得跨报告引用：上一份报告的 ID 在新报告里不成立（指纹随内容变）。
5. 不得只引用 ID 不引用内容：输出里要能让读者按 `location` 回去看原文。

## 3. 证据强度分级

从强到弱（决定置信度上限）：

1. **字节级一致**：摘要比对（APK v1/v2、iOS CodeResources）、`sealDigest` 命中。
2. **指令级关联**：DEX 方法引用 + 同一方法体内的调用点（`dexMethodReference`、`dexString` 同现）。
3. **符号级**：原生符号表（`nativeSymbol`）、Mach-O 符号（`machoSymbol`）。
4. **字符串级**：`dexString`、`nativeString` —— 只能证明「提到了」，不能证明「用了」。
5. **清单级**：`manifest`、`infoPlist`、`privacyInfo`、`provisioning` —— 证明「声明了」，不证明「执行了」。

置信度只能取低：字符串命中最多 `independentCapability`；清单声明最多 `suspected`；
只有字节级一致或指令级同方法体关联才允许 `confirmed`。

## 4. 覆盖与缺口必须一起写

任何结论都要附 `coverage` 里对应的维度状态（`full` / `partial` / `notCovered` / `failed` / `notScanned`）。
维度不是 `full` 时，结论最多 `suspected`，并在 `limitation` 里写明缺了什么。
证据不足时**不得**用「未发现」代替「未检查」。
