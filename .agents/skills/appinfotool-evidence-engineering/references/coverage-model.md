# 覆盖度与降级

| 状态 | 含义 | 允许的最高结论 |
| --- | --- | --- |
| covered | 该维度完整解析 | CONFIRMED |
| partial | 部分解析（超预算/部分 DEX） | SUSPECTED |
| notCovered | 形态不支持（如 AAB 组件） | 只能描述，不下结论 |
| notScanned | 本次未扫描 | UNKNOWN |
| failed | 解析失败（加密/加固/损坏） | UNKNOWN |

## 规则

- `failed` 不等于「安全」，也不等于「有问题」。
- 任一关键维度 `failed` 时，报告必须写出「该维度未覆盖」。
- 降级只降低结论强度，不隐藏证据。
