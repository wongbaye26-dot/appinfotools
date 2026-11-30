# 脱敏规则（Redaction）

版本：1.0.0
事实来源：`packages/analysis_model/lib/src/v3/secret_scanner.dart`、`secret_match.dart`

## 1. 永不入库的内容

- 完整私钥（PEM 块）、助记词、Keystore 密码、完整 API Key / Token。
- 完整 URL 里的 `token=`、`key=`、`secret=` 查询参数值。
- 证书私钥、`.p12` 口令。

## 2. 可以入库的内容

| 字段 | 规则 |
|---|---|
| `redactedValue` | 保留前 4–6 位与末 4 位，中间用 `…`：`AKIA…MPLE`；长度 < 12 的值整体打码 |
| `valueSha256` | 值的前 16 位十六进制，用于判定「同一条」而不泄露原文 |
| `location` | 包内路径 + 条目，例如 `assets/config.json` |
| `detail` | 只写类型与格式，例如「32 字节 base64，形似 Google API Key」 |

## 3. 展示与导出

- UI 的「查看明文」必须先在本地做哈希核对，核对不过只显示脱敏值。
- 报告 JSON / Markdown / SARIF 一律只出现 `redactedValue` 与 `valueSha256`。
- 复制到剪贴板只复制脱敏值；需要原文由用户自己从包里取。

## 4. Skill 的额外义务

- 引用 secrets 结果时，只能引用 `redactedValue` 与 `valueSha256`。
- 禁止在结论、备注、测试夹具里粘贴真实凭据；测试用 `AKIAEXAMPLE…` 这类假值。
- 发现测试夹具里出现真实可用凭据 → 立即停止并报告为 P0，不写入任何输出。
