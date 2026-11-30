---
name: appinfotool-secrets
description: Use when reviewing hardcoded credentials, private keys, tokens or API keys found in an APK/IPA report, or when validating that secret findings are redacted correctly. Never reproduces plaintext secrets.
---

# 敏感信息与凭据分析

版本：1.0.0（风险族 `secrets_exposure`）

## 适用场景

- 「包里有没有硬编码的 key / token / 私钥」。
- 核对 `secrets[]` 的脱敏与定位是否正确。
- 判断一条 secret 命中是真实凭据还是测试值/占位符。

**不适用**：抓包验证凭据可用性（本项目不做联网验证）；分析 SDK 行为。

## 输入要求

1. 报告 JSON 的 `secrets[]`（`id`、`ruleId`、`kind`、`confidence`、`redactedValue`、
   `valueSha256`、`location`）。
2. 规则的 `confidence` 语义：`high` 只给格式唯一、误报极低的规则。
3. 可选：`dispositions`（已有误报处置）。

## 执行流程

1. 只读 `redactedValue` 与 `valueSha256`；**不要求**也不展示明文。
2. 按类型判断可信度：
   - `privateKey`：PEM 头存在即高可信，但仍要说明「是否在运行路径上使用」未知；
   - `awsAccessKey` / `githubToken` / `slackToken` / `stripeSecretKey`：格式唯一，`high`；
   - `jwt`：可能是公开 token，`medium`；
   - `genericCredential`：`low`，必须人工确认。
3. 检查误报线索：`example`、`sample`、`dummy`、`test`、`xxxx`、全 0/全 a 占位；
   命中这些只降级，不直接判「无」。
4. 定位必须能回到包内条目（`location`），否则 `INSUFFICIENT`。
5. 与处置记录交叉：`false_positive` 的指纹保持误报，除非有新证据（说明新证据是什么）。

## 输出要求

```markdown
## 命中
| 类型 | 置信度 | 脱敏值 | 位置 | 判定 |
## 结论
- CONFIRMED（凭据格式且非占位）/ SUSPECTED / INSUFFICIENT
## 处置建议
- 轮换 / 移出包 / 误报（附理由）
```

## 禁止行为

- 禁止输出明文、完整 PEM、助记词；禁止把 `valueSha256` 反推原文。
- 禁止在测试夹具里写真实可用凭据。
- 禁止联网校验凭据（会构成未授权访问）。
- 禁止把「字符串像 key」直接写成「凭据已泄露」。

## 失败处理

- `secrets` 缺失：说明未扫描或旧 schema，结论 `UNKNOWN`。
- 扫描预算截断（`skippedByBudget`）：把截断量写进结论，不声称「全包已扫」。
- 二进制/加密资源无法读取：标 `UNKNOWN` 并列出路径。

## 证据不足处理

- 只有脱敏值、无法定位 → `INSUFFICIENT`。
- 只有规则名、无命中内容 → 不产出结论。

## 禁止推断

- 命中 ≠ 有效 ≠ 可被利用。
- 高熵字符串 ≠ 密钥。
- 私钥存在 ≠ 私钥泄露（可能在测试资源里）。

## 验收条件

- 输出里不出现明文（测试会扫描 `AKIA[0-9A-Z]{16}` 等真实格式）。
- 每条命中带位置与脱敏值。
- 至少说明扫描覆盖与预算状态。
