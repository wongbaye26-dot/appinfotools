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
