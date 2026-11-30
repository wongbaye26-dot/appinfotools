# 报告模板

```markdown
# <应用名> <版本> — AI 安全研判

> AI 生成，基于静态证据，不构成运行时结论。证据缺口见「覆盖度」。

## 概览

| 项 | 值 |
| --- | --- |
| 包名 | … |
| 平台 / 容器 | android / apk |
| 引擎 / 规则 | 3.1.0 / v16 |
| Provider / 模型 | deepseek / deepseek-chat |
| 结论 | suspected |

## 覆盖度

| 维度 | 状态 | 说明 |
| --- | --- | --- |
| manifest | covered | |
| dex | partial | 2/5 DEX 超预算 |

## 风险族

### data_exfiltration — suspected / HIGH

- 结论：…
- 证据：`ev_…`、`ev_…`
- 反证：…
- 缺口：缺少汇的运行时确认

## 局限

- 未做运行时验证；加固包 DEX 不可读部分未纳入。
```

## 规则

- 每个族必须写 `counterEvidence`（如果是正常应用如何解释）。
- 覆盖度必须在正文之前。
- 结论枚举与 `docs/ai-security/risk-taxonomy.md` 一致。
