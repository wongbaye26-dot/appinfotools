# 3.1.0 Stage 2 — AI Provider 层验收报告

- 日期：2026-11-30
- 分支：`feature/3.1.0-ai-security`
- 基线：Stage 1 完成后的 `f408cd1`
- 结论：**PASS（A05 通过；A06 部分通过，见「未完成项」）**

## 1. 交付内容

新包 `packages/ai_provider`（纯 Dart，无 Flutter 依赖）：

| 文件 | 职责 |
| --- | --- |
| `lib/src/types.dart` | `AiRequest/AiResponse/AiUsage/AiException/AiCancellationToken` |
| `lib/src/provider.dart` | `AiProvider` + `BaseAiProvider`（重试、错误分类、JSON 解析、用量估算） |
| `lib/src/transport.dart` | `HttpTransport` 抽象 + `IoHttpTransport`（`dart:io HttpClient`） |
| `lib/src/openai_compatible.dart` | OpenAI / DeepSeek / 通义千问兼容模式 / 任意兼容端点 |
| `lib/src/gemini.dart` | Gemini `generateContent`（Key 走请求头） |
| `lib/src/retry.dart` | 429/5xx/网络重试，指数退避，尊重 `Retry-After` |
| `lib/src/redaction.dart` | 日志脱敏（sk-/ghp_/AIza/Bearer/api_key/私钥块） |
| `lib/src/credential_store.dart` | `CredentialStore` 抽象 + `MemoryCredentialStore` |

## 2. 设计决策

1. **HTTP 用 `dart:io HttpClient` 薄封装**，不新增第三方依赖。理由：依赖审计可控；
   包体不变；取消/超时逻辑自己掌握。代价：重定向、gzip、连接池细节需自己确认。
2. **Provider 不判定安全结论**，只做请求/响应映射与错误分类；判定在 Stage 4。
3. **日志与异常一律脱敏**：`redactForLog` 覆盖常见 Key 形态；Provider 不记录 prompt。
4. **用量不编造**：Provider 不返回 usage 时，用字符数/4 估算并标 `estimated: true`。
5. **429 的 `Retry-After` 优先**，否则指数退避 1s/2s/4s，上限 8s、最多 3 次；
   401/403/格式错误不重试（重试只会放大账单）。

## 3. 测试证据

```
cd packages/ai_provider && dart test
00:00 +11: All tests passed!
cd packages/ai_provider && dart analyze
No issues found!
```

覆盖的用例（11 条，全部用本机 `HttpServer`，无外网）：

- OpenAI 兼容：鉴权头、请求体（model/messages/response_format）、usage 解析；
- `finish_reason=length` → `truncated=true`；
- 401 不重试（计数 1）；500 重试后成功（计数 2）；429 读 `Retry-After` 后成功；
- 超时 → `timeout`；非 JSON 文本 → `invalidJson`；
- Gemini：Key 只在请求头、URL 不含 Key、body 结构（systemInstruction/contents）；
- 取消后不发请求（服务端计数 0）；
- 脱敏：sk-/Bearer/api_key=/私钥块；
- 内存凭据存储读写删。

## 4. 验收对照

| 项 | 结果 | 说明 |
| --- | --- | --- |
| A05 Provider mock 测试 | PASS | 四种 Provider 形态中三种走兼容协议，Gemini 单独实现 |
| A06 Key 安全 | **PARTIAL** | 传输/日志/异常已脱敏；持久化仍是内存实现 |

## 5. 未完成项与原因

- **系统凭据库持久化**未做：需要 `flutter_secure_storage`（原生插件 + 三平台配置，
  Linux 还要求 libsecret 头文件）。会让 CI 的 Linux 构建多一个系统依赖，属于产品级决定，
  建议在 Stage 4（设置界面）前由你确认；`CredentialStore` 接口已留好。
- 流式输出未实现：Stage 4 需要「边生成边显示」时再加；目前一次性响应足够做校验。
- Token 价格表未内置：没有官方价目就不写死数字，只记录 usage。

## 6. 风险

- 兼容端点（用户自填 baseUrl）能力未知：按最小假设（OpenAI 形态）处理，失败时返回可读错误。
- 本地 HTTP mock 只能证明协议映射，不能证明真实 Provider 的限流/超时行为；
  真实调用需在 Stage 4 用用户自己的 Key 手验，不写进 CI。
