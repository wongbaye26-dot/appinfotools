# Provider 适配差异

| Provider | 端点 | 认证头 | 备注 |
| --- | --- | --- | --- |
| OpenAI | `/v1/chat/completions` | `Authorization: Bearer` | `response_format: json_object` |
| DeepSeek | `https://api.deepseek.com/chat/completions` | Bearer | 兼容 OpenAI 形态 |
| Gemini | `/v1beta/models/{model}:generateContent` | `x-goog-api-key` | 请求体结构不同 |
| 通义千问 | DashScope compatible-mode `/compatible-mode/v1` | Bearer | 兼容 OpenAI |
| OpenAI-Compatible | 用户填 baseUrl | Bearer | 能力未知，按最小假设 |

## 统一注意

- 超时包含连接 + 首字节 + 整体；流式要有 idle 超时。
- 429 读 `Retry-After`；无则指数退避 1s/2s/4s，最多 3 次。
- 响应 `finish_reason=length` 视为截断，要求重发或缩短证据。
- 模型 id 由用户选择；未知模型不猜上下文窗口，按保守预算。
