# 3.1.0 Stage 6 — iOS 重签名对比

日期：2026-11-30
分支：`feature/3.1.0-ai-security`
范围：iOS 签名/描述文件可比较字段 → 差异证据 → 对比研判。

## 结论

**PASS（引擎与编排）+ 样本受限**

| 验收 | 结论 | 证据 |
| --- | --- | --- |
| iOS 签名字段可比较 | PASS | 适配层新增 6 个字段 + 2 个集合；`package_diff_adapter_test` 29 条通过 |
| 未读取 ≠ 没有 | PASS | 签名材料缺失 → `unsupported(diagnostic)`；`unknown` 不进「相同」 |
| 平台正确 | PASS | `packageOf(platform: 'ios')` → `metadata.platform == 'ios'`（单测断言） |
| 引用校验 | PASS | 复用 Stage 4/5 校验器 |
| 真实 IPA 成对样本 | **未验证** | 仓库无 IPA 夹具，iOS 对比只有合成差异单测 |

## 变更

`lib/models/analysis/package_diff_adapter.dart`：

- 字段：
  - `ios.signature.materials`：签名材料是否可读；
  - `ios.signature.codeSignatureDir`：`_CodeSignature/` 是否存在；
  - `ios.signature.embeddedProvision`：`embedded.mobileprovision` 是否存在；
  - `ios.signature.codeSignatureEntries`：CodeSignature 条目数；
  - `ios.profile.uuid`、`ios.profile.expiration`。
- 集合：`ios.teamIdentifiers`、`ios.certificates`（证书 SHA-256 指纹）。
- 语义：
  - 材料缺失记 `unsupported(diagnostic: 'signature materials were not read')` —— 这是「没读到」，不是「没签名」；
  - 证书链读到但为空 → `extracted([])`，表示「读了，确实没有」；
  - `signature.verdict` 仍是平台中立的验证结论，不把工具产物（如本机是否装 codesign）混进差异。

`packages/ai_analysis`：`DiffEvidenceBuilder.packageOf(..., String platform = 'android')`。

## 关键决定

1. **只比包内事实，不比工具状态**：`verdict` 参与比较，因为它是「这个包签得对不对」；本机是否装了 `codesign` 不参与，因为它不是包的属性。
2. **证书指纹用集合**：重签名最常见的表现就是证书整体替换，集合差异比逐字段更能表达「换了一把钥匙」。
3. **描述文件 UUID 单独成字段**：UUID 变了通常意味着重新生成描述文件，而证书可能没变 —— 两者混在一起会丢掉这个区分。

## 验证

```bash
flutter test test/package_diff_adapter_test.dart   # 29 passed
cd packages/ai_analysis && dart test               # 16 passed（含 iOS 对比）
flutter analyze && flutter test                    # 根全量
```

## 已知限制

- **没有真实 IPA 成对样本**：iOS 重签名对比的形态（例如 Provisioning Profile 过期、Team 变更）没有被真实包验证。
- 差异证据按维度聚合，证书被截断时只能看到计数。
- 不比较 entitlements 的逐项差异（目前整包 `signature.verdict` + 描述文件字段）；若要逐项，需先把 entitlements 规范化成集合。

## 下一阶段准入

Stage 7：AI 设置 / 任务 / 结果 / 历史 UI —— Provider 配置、Key 输入、单包与对比两种任务的发起、结果展示与历史记录。
