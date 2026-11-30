# Skills 与运行时规则的关系

这里说明「项目内置 Skills」（`.claude/skills/`）与运行时分析引擎的边界，避免两套规则互相漂移。

## 单一事实来源

| 事实 | 来源 |
|---|---|
| 分类枚举、严重度、置信度、证据来源 | `packages/analysis_model/lib/src/security_finding.dart` |
| 报告结构 | `packages/analysis_model/lib/src/report_schema.dart` + `docs/contracts/analysis-report-v16.schema.json` |
| 风险规则 id | `packages/apk_parser/lib/src/security/android_security_rules.dart`、`packages/ipa_parser/lib/src/security/ios_crypto_theft_chain.dart` 等 |
| 误报处置 | `lib/utils/disposition_store.dart` |
| 敏感信息模型 | `packages/analysis_model/lib/src/v3/secret_match.dart`、`secret_scanner.dart` |

Skills 不定义新分类、不复制规则表，只引用上述事实。
`tool/skills/validate_skills.py` 在 CI 中比对 JSON 映射与 Dart 枚举，发现漂移即失败。

## 与运行时提示词的分工

当前应用内**没有** AI 提示词或大模型调用：判定逻辑全部在 Dart 引擎里，`finding` 文案由
`lib/gen/strings*.g.dart` 的本地化键渲染。因此：

- Skills 只教 Agent「怎么读证据、怎么下结论」，不承担应用行为；
- 如果未来加入运行时 AI，提示词必须引用本目录的 `risk-taxonomy.json` 与
  `_shared/verdict-policy.md`，不得另起一套分类词表；
- 两边的版本号必须一致，由 `validate_skills.py` 的 S04 检查（当前分类 1.0.0、schema 16）。

## 改一处要改四处

1. 改 Dart 枚举/规则 → 2. 改 `.claude/skills/_shared/risk-taxonomy.json` 与 `risk-taxonomy.md`
→ 3. 检查受影响的 `SKILL.md` → 4. 在 `CHANGELOG.md` 记「风险分类版本 X.Y.Z」。

## 验收

`python3 -m unittest tool/skills/test_skills.py -v` 覆盖 S01–S08：
发现、可解析、引用存在、分类一致、伪造证据拒绝、证据不足降级、钱包/OCR/相册误判、测试失败即未完成。
