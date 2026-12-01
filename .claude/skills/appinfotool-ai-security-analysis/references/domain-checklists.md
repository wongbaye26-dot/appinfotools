# 领域检查清单（节选）

## 权限与组件（Android）

- 危险权限只说明「可申请」，不说明「已使用」。
- exported 组件 + intent-filter 是攻击面，不等于被利用。
- 深链 scheme 需与网络汇/数据读取同时出现才升级。

## iOS 用途声明

- `NS*UsageDescription` 是声明文本，可能为空或与实际行为不符。
- 扩展（appex）的声明与主 App 分开看。

## SDK 与隐私

- LibChecker 命中 = 库存在；不等于初始化、不等于上传。
- `PrivacyInfo.xcprivacy` 声明的是「声明」，不是运行时行为。

## 密钥与凭据

- 只报脱敏值与哈希；明文永不落报告。
- 误报常见于测试 token、示例 key、占位符。

## 数据流

- 源：相册读取、OCR 文本、剪贴板、设备标识、助记词输入。
- 汇：HTTP/DNS/WebSocket、文件写出、日志、Intent 外发。
- 只有源没有汇：CAPABILITY_ONLY。

## 完整性

- 签名变化 = 被修改过；不等于恶意。
- V1/V2/V3 不一致要指出具体方案与摘要。
- 加固/加壳导致 DEX 不可读：标 UNKNOWN，不猜。

## iOS 内嵌动态库（含注入式 .dylib）

- `.app/` 根目录下的 `.dylib` 是注入足迹；`Frameworks/` 下的是正常依赖。位置只说明「怎么进来的」，不说明「做了什么」。
- 能力按**文件**归因：剪贴板、Keychain、网络、截图、WebView 注入、加密原语、钱包 SDK、写死地址。证据里应有 `dylib:<path>` 条目。
- 「钱包原语 + 外带通道」才是盗 U 的能力组合；只有设备指纹/Keychain/上报域名，按 SDK 行为描述，不升级为盗 U。
- 上报域名（如 `api.appanalytics.io`）只能说明「往哪发」，不能说明发了什么；没有请求体证据时标 CAPABILITY_ONLY。
- 动态库未保留字节 / 未扫描时，先看覆盖率，不得用「包里没发现」代替「没看」。
