# 证据强度与置信度

| 证据来源 | 强度 |
| --- | --- |
| sealDigest、officialBaseline | 5 |
| dexMethodReference | 4 |
| nativeSymbol、machoImport、loadGraph | 3 |
| dexString、privacyInfo | 2 |
| manifest、infoPlist | 1 |

## 映射

| 条件 | 最高置信度 |
| --- | --- |
| 无证据或引用无效 | INSUFFICIENT |
| 强度 ≤ 2 | CAPABILITY_ONLY |
| 强度 = 3 或 coverage=partial | SUSPECTED |
| 强度 ≥ 4 且 coverage=covered | CONFIRMED |

## 额外约束

- `cryptoAsset` 缺 `dataSink` 或 `dataTransform` → 最高 CAPABILITY_ONLY。
- `signatureVerdict=toolUnavailable` → 只能 NOT_VERIFIED，绝不 MODIFIED_OR_INVALID。
- 任一关键维度 `failed` → 该族最高 UNKNOWN。
