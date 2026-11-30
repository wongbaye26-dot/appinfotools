# 证据包字段

| 字段 | 说明 |
| --- | --- |
| `packageId` | 样本唯一标识（sha256 或分析 run id） |
| `platform` | android / ios |
| `coverage` | 每维度状态：covered / partial / notCovered / notScanned / failed |
| `evidence[]` | 见下表 |
| `budget` | `estimatedTokens`、`truncated`、`droppedReasons[]` |

## evidence 条目

| 字段 | 必填 | 说明 |
| --- | --- | --- |
| `id` | 是 | 与本地 `SecurityEvidence.evidenceId` 完全一致 |
| `source` | 是 | manifest / dexString / sealDigest / loadGraph … |
| `location` | 是 | 机器可读位置（文件/偏移/类名） |
| `strength` | 是 | 1–5，映射见 `docs/ai-security/evidence-policy.md` |
| `summary` | 是 | 事实描述，不加判断词 |
| `redactedValue` | 否 | 仅脱敏值 |

## ID 规则

- 有显式 `id` 用它；没有则用 `evidenceId` 派生值。
- 导出到模型前**必须**固化，不能每次现算。
- 校验器不接受：空、重复、格式不符、跨样本。
