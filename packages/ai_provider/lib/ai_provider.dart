/// Provider-neutral AI client.
///
/// 设计约束（见 docs/audit/APPINFOTOOL_3.1.0_BASELINE_AUDIT.md 与 Stage 2 报告）：
/// - 默认零第三方依赖，HTTP 用 `dart:io HttpClient` 薄封装，便于替换与审计；
/// - Provider 只做「请求映射 / 响应解析」，不做任何安全判定；
/// - 日志与异常不得包含 API Key 或完整 prompt。
library;

export 'src/credential_store.dart';
export 'src/gemini.dart';
export 'src/openai_compatible.dart';
export 'src/provider.dart';
export 'src/redaction.dart';
export 'src/retry.dart';
export 'src/transport.dart';
export 'src/types.dart';
