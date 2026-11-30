# 风险分类（唯一事实来源）

机器可读版本：`risk-taxonomy.json`（version 1.0.0，reportSchemaVersion 16）。
本文件与 JSON 必须同步；`tool/skills/validate_skills.py` 会校验 Skills 引用的一致性。

| 族 id | 名称 | SecurityCategory 映射 | 最低升级条件 |
| --- | --- | --- | --- |
| permission_exposure | 权限与组件暴露 | configuration | 权限/组件证据 + 对应读写行为 |
| sdk_privacy | SDK 与隐私 | thirdPartySdk, network | 库存在 + 调用/初始化 + 外发目的地 |
| secrets_exposure | 密钥与凭据 | （SecretKind 独立） | 有效凭据形态 + 可读位置 |
| data_exfiltration | 数据外传 | dataExfiltration, network | 源 + 变换 + 汇 三类证据 |
| crypto_theft | 数字资产盗取 | cryptoAsset, ocrImage, photoAccess, deviceData | 助记词/私钥源 + 外发汇 |
| integrity_tampering | 完整性篡改 | backgroundTask, configuration | 可验证的完整性破坏 |

## 结论枚举

- `confirmed`：证据链完整且强度 ≥4。
- `suspected`：有强证据但链路不完整，或覆盖度为 partial。
- `capability_only`：只有能力（权限/库/符号），没有行为证据。
- `unknown`：关键维度未覆盖。
- `not_applicable`：该族与样本形态无关（如 AAB 无签名分析）。

## 禁止

- 用「声明」代替「行为」。
- 用「解析失败」推导「有问题」。
- 在报告之外给终局定性（如「间谍软件」）。
