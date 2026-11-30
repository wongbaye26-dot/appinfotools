# 风险分类（6 族）

唯一事实来源：`docs/ai-security/risk-taxonomy.json`（version 1.0.0，reportSchemaVersion 16）。
本文件是同一份定义的中文展开，改一处必须同步另一处。

## permission_exposure

- 映射 `SecurityCategory.configuration`。
- 证据：危险权限、exported 组件、深链、FileProvider 路径。
- 升级条件：权限 + 对应数据读取/写出证据。单独声明只能 CAPABILITY_ONLY。

## sdk_privacy

- 映射 `SecurityCategory.thirdPartySdk`、`network`。
- 证据：LibChecker 命中、SBOM 组件、隐私清单、网络域。
- 升级条件：SDK 存在 + 初始化/调用证据 + 外发目的地。

## secrets_exposure

- 证据：`SecretMatch`（8 类），只带脱敏值与 `valueSha256`。
- 升级条件：有效凭据形态 + 可被运行时读取的位置（非测试资源）。

## data_exfiltration

- 映射 `SecurityCategory.dataExfiltration`、`network`。
- 证据：源（相册/OCR/设备标识/剪贴板）→ 变换 → 汇（HTTP/DNS/文件/日志）。
- 升级条件：源与汇都有证据，且存在数据形态关联。

## crypto_theft

- 映射 `SecurityCategory.cryptoAsset`、`ocrImage`、`photoAccess`、`deviceData`。
- 证据：助记词/私钥输入、截图/OCR、剪贴板监听、网络汇。
- 升级条件：助记词/私钥源 + 外发汇；只有 OCR/相册权限不构成盗取。

## integrity_tampering

- 映射 `SecurityCategory.backgroundTask`、`configuration`。
- 证据：签名方案不一致、seal 摘要不符、CodeResources 变更、动态加载（`DexClassLoader`）、加固特征。
- 升级条件：可验证的完整性破坏；签名变化本身不等于恶意。

## 结论枚举

`confirmed` / `suspected` / `capability_only` / `unknown` / `not_applicable`。
