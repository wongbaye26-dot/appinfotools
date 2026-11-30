# 风险分类映射（六大风险族）

版本：1.0.0
机器可读版本：`risk-taxonomy.json`（测试以此为唯一断言源）
运行时枚举：`packages/analysis_model/lib/src/security_finding.dart`

## 1. 分类不是自造的

运行时 `SecurityCategory` 有 10 个值：`photoAccess`、`ocrImage`、`dataExfiltration`、
`network`、`thirdPartySdk`、`backgroundTask`、`deviceData`、`configuration`、
`cryptoAsset`、`other`。六个风险族是**跨分类的分析视角**，不是新的分类枚举：

| 风险族 | 中文 | 覆盖的运行时分类 | 负责 Skill |
|---|---|---|---|
| `permission_exposure` | 权限与组件暴露 | `configuration` | `appinfotool-permission-components` |
| `sdk_privacy` | 第三方 SDK 与隐私采集 | `thirdPartySdk` | `appinfotool-sdk-privacy` |
| `secrets_exposure` | 敏感信息与凭据 | `other`（secrets 是独立模型，不走 findings） | `appinfotool-secrets` |
| `data_exfiltration` | 数据外发与网络汇聚 | `dataExfiltration`、`network` | `appinfotool-dataflow-crypto` |
| `crypto_theft` | 加密资产盗取 | `cryptoAsset`、`ocrImage`、`photoAccess`、`deviceData` | `appinfotool-dataflow-crypto` |
| `integrity_tampering` | 签名、完整性与动态加载 | `backgroundTask`、`configuration` | `appinfotool-integrity` |

## 2. 版本同步规则

改任何一项都要四处同步，缺一不算完成：

1. `packages/analysis_model/lib/src/security_finding.dart`（枚举/语义）
2. `risk-taxonomy.json` + 本文（`version` 递增）
3. 受影响的 `SKILL.md` 与运行时提示词（如果存在）
4. `CHANGELOG.md` 增加一行「风险分类版本 X.Y.Z」

`tool/skills/validate_skills.py` 会拒绝「JSON 里出现 Dart 枚举没有的分类」和
「规则前缀在代码里找不到」这两种漂移。
