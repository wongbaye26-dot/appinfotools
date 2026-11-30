/// AI 分析的证据层：把静态分析结果打包成「模型只能引用这些 ID」的封闭集合。
///
/// 三条硬规则：
/// 1. 证据 ID 来自分析引擎（`SecurityEvidence.evidenceId` / 工件 `stableId`），
///    不在这里重新生成，否则同一份样本两次分析会得到两套 ID；
/// 2. 敏感信息只出脱敏值与哈希，明文永不进入证据包；
/// 3. 覆盖不足时给出明确的拒绝理由，而不是让模型「猜」。
library;

export 'src/builder.dart';
export 'src/models.dart';
export 'src/prompt.dart';
export 'src/validator.dart';
