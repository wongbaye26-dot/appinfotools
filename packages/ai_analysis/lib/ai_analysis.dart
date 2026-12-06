/// 单包 AI 研判的编排层：证据包 → 分批调用 → 引用/策略校验 → 合并结论。
///
/// 这一层的职责边界：
/// - **不做**静态分析（由解析/规则引擎负责）；
/// - **不做** Provider 协议（由 ai_provider 负责）；
/// - **不做**证据选择（由 ai_evidence 负责）；
/// - 只负责「问了什么、收到什么、能不能接受、怎么合并」。
library;

export 'src/models.dart';
export 'src/diff_evidence.dart';
export 'src/orchestrator.dart';
export 'src/prompt.dart';
export 'src/report_html.dart';
export 'src/report_text.dart';
