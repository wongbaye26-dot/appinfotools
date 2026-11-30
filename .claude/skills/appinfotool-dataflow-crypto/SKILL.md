---
name: appinfotool-dataflow-crypto
description: Use when tracing sensitive data flows (photos, OCR text, device identifiers, clipboard, mnemonic/private key) toward network sinks, or when assessing crypto-wallet theft chains. Requires evidence of both source and sink; capability alone must stay CAPABILITY_ONLY.
---

# 数据外发与加密资产分析

版本：1.0.0（风险族 `data_exfiltration`、`crypto_theft`）

## 适用场景

- 「OCR 出来的文字会不会被上传」「相册访问 + 网络请求是不是在传照片」。
- 钱包应用：助记词/私钥是否可能离开设备、剪贴板是否被替换。
- 网络线索：域名、IP、明文上传接口、可疑上报路径。

**不适用**：运行时抓包（本工具静态）；单看权限/SDK 下结论。

## 输入要求

1. 报告 JSON：`findings`（`category` 为 `dataExfiltration`/`network`/`cryptoAsset`/`ocrImage`/`photoAccess`/`deviceData`）、
   `findings[].dataSource/dataSink/dataTransform/relationship`、`security.evidence[]`、`network`、`coverage`。
2. DEX 调用证据：`dexMethodReference` + 同方法体调用点（`ANDROID-RULE-C` 分支）。
3. iOS：`ios_call_graph` 的敏感导入与直接调用边；ObjC 派发不可见时只能给能力级。

## 执行流程

1. **源**：数据从哪里来？（`dataSource` 必须有对应证据：`photoAccess`/OCR 能力/剪贴板/设备标识）
2. **跳**：有没有同一方法体内的「读 → 变换 → 发送」？（`dataTransform` 是方法签名，不是寄存器）
3. **汇**：去向是哪里？（`dataSink` + `network.domains`/`endpoints` 证据）

三问缺一，最多 `SUSPECTED`；缺两问及以上 → `CAPABILITY_ONLY` 或 `INSUFFICIENT`。

## 钱包专项（crypto_theft）

逐条核对，全部为「是」才可能 `CONFIRMED`：

1. 是否处理助记词/私钥/种子（`cryptoAsset` 证据：字面量、BIP39 词表、Keystore、`secp256k1` 符号）？
2. 是否把该数据交给网络/剪贴板/外部进程（`dataSink` 证据）？
3. 是否存在同一方法体或同一条调用链上的传输点（`dataTransform` / 调用图边）？

任一条为「否」→ 结论只能是 `CAPABILITY_ONLY`（钱包的正常功能也会读写这些数据）。
正常钱包**不应**因为「有助记词处理 + 有网络权限」被判为盗取。

## OCR / 相册误判防线

- OCR SDK 存在 → `CAPABILITY_ONLY`。
- OCR + 相册 + 网络同时存在 → `SUSPECTED`（三条线索各自独立），必须写明「未证实同一数据流」。
- 只有截图能力（`MediaProjection`）→ 能力级，不上调。

## 输出要求

```markdown
## 数据流
| 源 | 跳 | 汇 | 结论 | 证据 ID |
## 钱包三问
1. 处理密钥？是/否（证据）
2. 交给外部？是/否（证据）
3. 同链传输点？是/否（证据）
## 网络线索
| 类型 | 值 | 证据 |
## 未证实环节
- <缺哪一跳> — 影响
```

## 禁止行为

- 禁止把「有网络请求」写成「在上传用户数据」。
- 禁止把 OCR/相册/钱包能力直接定性为恶意。
- 禁止补全缺失的中间跳；`relationship` 必须写明未证实部分。
- 禁止用域名相似度断定「同一团伙」。
- 禁止跨包拼接证据（A 包的源 + B 包的汇不成立）。

## 失败处理

- 加固/加密导致 DEX 不可读：`UNKNOWN`，附 `ANDROID-PACKER`/`IOS-ENCRYPTED-BINARY` 证据。
- 调用图截断（`truncated`）：结论降级并写截断预算。
- `network` 为空：写「未提取到网络线索」，不等于「没有联网」。

## 证据不足处理

- 只有 `domains` 没有请求代码 → `CAPABILITY_ONLY`。
- 只有调用点没有数据参数 → `SUSPECTED` 上限。

## 禁止推断

- 域名归属 ≠ 数据用途。
- 权限 + SDK ≠ 数据流。
- 钱包 + 网络 ≠ 盗取。

## 验收条件

- 每条 `CONFIRMED` 都有源、跳、汇三段证据 ID。
- 钱包案例必须显式回答三问。
- 至少一条「未证实环节」（若三段齐全则写「无」并说明方法级定位）。
