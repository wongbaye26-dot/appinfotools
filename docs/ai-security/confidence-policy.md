# 置信度政策

| 输入条件 | 允许的最高结论 |
| --- | --- |
| 无证据 / 引用无效 | INSUFFICIENT（不产出结论） |
| 最高强度 ≤ 2 | CAPABILITY_ONLY |
| 强度 = 3 或覆盖度 partial | SUSPECTED |
| 强度 ≥ 4 且覆盖度 covered | CONFIRMED |
| 关键维度 failed | UNKNOWN |

## 特别规则

- `crypto_theft` 缺 dataSink 或 dataTransform：最高 CAPABILITY_ONLY。
- `signatureVerdict = toolUnavailable`：最高 NOT_VERIFIED，禁止 MODIFIED_OR_INVALID。
- 同一结论多条证据时按最强证据定级，但报告列出全部。

## 置信度标签

`HIGH` / `MEDIUM` / `LOW` / `INSUFFICIENT`，与结论枚举分开（结论说「多确定」，置信度说「证据多强」）。
