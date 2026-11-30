---
name: appinfotool-ai-provider-integration
description: >
  Add or change AI provider adapters for OpenAI, DeepSeek, Gemini, Qwen and any
  OpenAI-compatible endpoint: request/response mapping, streaming, timeouts,
  cancellation, retries, rate limits, JSON-mode validation and token accounting.
  Use when implementing provider code, debugging a provider error, or reviewing
  API key storage.
---

# AI Provider 集成

## 触发条件

- 新增 Provider 或修改已有适配。
- 处理超时、取消、429/5xx、无效 JSON、断流。
- 审查 Key 存储、日志脱敏、成本计算。

## 不适用场景

- Prompt 内容与判定政策（用 `appinfotool-ai-security-analysis`）。
- 证据包构造（用 `appinfotool-evidence-engineering`）。

## 前置检查

1. 读 `docs/ai-security/privacy-policy.md` 与 `runtime-prompt-policy.md`。
2. 确认没有把 Key 写进 shared_preferences、测试夹具、日志。
3. 确认 HTTP 实现选择（`dart:io HttpClient` 薄封装或 http 依赖）已由用户批准。
4. 读现有 `package:app_analysis` 的超时/取消约定，保持一致。

## 执行工作流

1. **接口**：`AIProvider` 统一 `complete(AIRequest) → AIResponse`，含 `stream`、`cancel`、`usage`。
2. **适配**：每个 Provider 一个文件，只做请求/响应映射，不做业务判断。
3. **错误分类**：网络 / 超时 / 401 / 429 / 5xx / 无效 JSON / 截断，分别可重试与否。
4. **重试**：只重试幂等失败（429/5xx/网络），指数退避 + 上限；用户取消立即停。
5. **校验**：响应必须过本地 JSON schema；失败重试一次，再失败返回可读错误。
6. **计量**：记录 input/output tokens（Provider 返回则用，不返回则估算并标注 estimated）。
7. **日志**：不含 Key、不含完整 prompt、不含证据全文；只留 requestId、耗时、状态。

## 输入要求

- Provider 名称、baseUrl、模型 id、API 形态（OpenAI 兼容 / 自有）。
- 是否流式、超时预算。

## 输出要求

- 统一 `AIResponse{text, json, usage, latencyMs, providerRequestId, finishReason}`。
- 错误对象含 `kind`、`retryable`、`httpStatus`、用户可读文案（本地化键）。

## 禁止行为

- 禁止把 Key 写进日志、异常、崩溃上报。
- 禁止在无用户操作时后台发起请求。
- 禁止把 Provider 返回的文本直接当结论（必须过 schema 校验）。
- 禁止编造价格或 token 数。

## 失败处理

- 429：按 Retry-After 或指数退避；超过上限给「稍后重试」。
- 无效 JSON：附原始响应摘要（截断、去敏）便于排查。
- 用户取消：保留已收到的部分内容，状态记 cancelled。

## 测试和验收要求

- 每个 Provider 至少 3 条 mock：正常、429、无效 JSON。
- 取消测试：取消后不再发请求、不再回调。
- 断言日志中不出现 Key 与证据全文。

## References

- `references/provider-adapters.md`：各 Provider 的端点与差异。
- `references/provider-security.md`：Key 存储、脱敏、审计。
