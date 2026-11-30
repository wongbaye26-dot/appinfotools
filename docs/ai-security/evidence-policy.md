# 证据政策

## 强度分级

| 强度 | 来源 |
| --- | --- |
| 5 | sealDigest、officialBaseline |
| 4 | dexMethodReference |
| 3 | nativeSymbol、machoImport、loadGraph |
| 2 | dexString、privacyInfo |
| 1 | manifest、infoPlist |

## 引用规则

1. 结论必须附 Evidence ID，ID 必须在本次发送的证据集合内。
2. 引用 Artifact 必须真实存在且属于同一样本。
3. 未发送的证据不得被引用（本地校验器拒绝整包）。
4. 证据不足时输出 `insufficient`，不补全假设。

## 覆盖度

- 结论不得高于 `docs/ai-security/confidence-policy.md` 的映射上限。
- `failed` / `notScanned` 的维度必须在报告中显式列出。
