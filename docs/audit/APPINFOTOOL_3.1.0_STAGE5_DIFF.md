# 3.1.0 Stage 5 — 双包对比研判（Android 原包 vs 加固包）

日期：2026-11-30
分支：`feature/3.1.0-ai-security`
范围：`PackageDiff` → 带方向证据 → 对比模式编排 → 契约校验。

## 结论

**PASS**（A14 双包 diff 的引擎与 AI 编排部分）。

| 验收 | 结论 | 证据 |
| --- | --- | --- |
| 差异 → 证据 | PASS | `DiffEvidenceBuilder` 单测 4 条 |
| 方向固定 | PASS | 系统提示显式 BASE/TARGET；集成测试断言提示含两侧 |
| 引用校验 | PASS | 引用未发送证据 → 整批作废（复用 Stage 4 校验器） |
| 无差异拒绝 | PASS | 无证据时不调用模型，返回 `diff_evidence_insufficient` |
| 契约 | PASS | 输出过 `ai-report-1` JSON Schema；`comparison` 单独返回 |
| 真实成对样本 | **未验证** | 仓库没有「同一应用原包 + 加固包」样本；集成测试用两份不同真实包 |

## 新增

- `packages/ai_analysis/lib/src/diff_evidence.dart`
  - `DiffEvidenceBuilder.candidates(diff, baseArtifactId:, targetArtifactId:)`：
    - 集合按维度聚合（`ev_diff_<dimension>_added`），成员最多列 12 项，其余只给计数并标 `truncated`；
    - 字段逐条（`ev_diff_<field>_<added|removed|changed>`），payload 同时写两侧值与状态；
    - `comparable == false` 的集合产出 `ev_diff_<dimension>_unknown`，**不产出「无变化」**。
  - `DiffEvidenceBuilder.packageOf(...)`：以 `requireDynamicWhenHardened: false` 打包 —— 加固样本没有可读 DEX 字符串是常态，不能因此拒绝解释差异。
  - `unknownSets(diff)`：给调用方单独呈现「两侧没都读到」的维度。
- `AiAnalysisMode { singlePackage, diff }` 与 `AiComparison{baseArtifactId,targetArtifactId,baseLabel,targetLabel}`。
- `buildAiDiffSystemPrompt(...)`：三条对比专属规则 —— 方向固定、变更≠风险、两侧都要证据。
- `AiAnalysisResult.comparison`：只在 `toJsonWithExecution()` 出现。

## 关键决定

1. **集合聚合、字段展开**：加固包一次新增几十个原生库，逐条会烧光预算，让模型只看得到第一个维度。
2. **unknown 也是证据**：如果直接丢弃不可比维度，模型会默认为「两边一样」。给它一条只能写「无法判断」的证据更诚实。
3. **加固不拒绝对比**：单包模式里「加固 + 无动态证据」拒绝是对的；对比模式下加固正是待解释对象，拒绝等于什么都不说。
4. **comparison 不进契约**：契约 `additionalProperties:false`，两侧信息属于本工具上下文，不属于报告本体。
5. **方向写进系统提示而不是模型推断**：方向反了会把「新增高危权限」讲成「移除」。

## 验证

```bash
cd packages/ai_analysis && dart test      # 15 passed（含 6 条对比）
cd packages/ai_analysis && dart analyze   # clean
flutter test test/ai_diff_integration_test.dart  # 1 passed
flutter analyze && flutter test           # 根全量
```

集成测试：两份真实夹具 APK → 真实解析 → `diffSubjectOf` + `diffSubjects` → `DiffEvidenceBuilder.packageOf` → 对比模式编排（回显 Provider）→ `ai-report-1` 校验零违规，且所有引用都在发送集合内。

## 已知限制

- **没有同一应用的原包/加固包成对样本**：链路被真实解析数据验证，但「加固包特有形态」没有被真实成对样本覆盖。
- 差异证据按维度聚合，模型看不到被截断成员的具体名字（`truncated=true` 已告知，但不能据此下结论）。
- 只覆盖 Android 差异模型；iOS 重签名对比（Stage 6）复用同一编排，需先补 iOS 侧差异字段。

## 下一阶段准入

Stage 6：iOS 原包 vs 重签名包 —— 明确 `codesign`/`CodeResources`/描述文件/entitlements 哪些字段可比较，缺失时记 `unknown` 而不是「没变」。
