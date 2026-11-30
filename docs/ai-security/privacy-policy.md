# 隐私政策（AI 功能）

## 默认

- 默认**不上传**完整 APK/IPA；只发送结构化证据。
- 首次使用必须由用户开启 AI 功能并阅读发送范围。
- 每次发送前展示：包含哪些证据、估算 token、目的地 Provider。

## 数据分级

| 级别 | 例子 | 是否可发送 |
| --- | --- | --- |
| Public | 包名、版本、权限名 | 是 |
| Internal | 文件路径结构、组件名 | 是（可关闭） |
| Sensitive | 域名、证书 subject、字符串片段 | 需确认 |
| Secret | 密钥明文 | **永不**；只发脱敏值与哈希 |

## 存储

- API Key 只进系统凭据库（macOS Keychain / Windows Credential Manager / Linux Secret Service），不落 shared_preferences、不落日志。
- 任务记录只存结论与 Evidence ID，不存原始证据全文。

## 第三方

- Provider 域名、模型名、请求时间、token 用量可审计。
- 不做后台自动上传；无用户操作不发起请求。
