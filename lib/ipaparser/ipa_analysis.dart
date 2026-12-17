// IPA 分析入口已移到 `ipa_parser` 包，CLI 与 GUI 共用同一份实现。
//
// 这里保留原导入路径（`package:apk_info_tool/ipaparser/ipa_analysis.dart`），
// 只做 re-export；实现见 `packages/ipa_parser/lib/src/ipa_analysis.dart`。

export 'package:ipa_parser/ipa_parser.dart'
    show IpaAnalysis, IpaAnalysisReader, IpaParseStage, IosNestedBinary;
