---
name: appinfotool-sdk-privacy
description: Use when analyzing third-party SDKs, trackers, libraries or privacy manifests in an APK/IPA report — including LibChecker-based identification, SBOM components, and iOS PrivacyInfo.xcprivacy. Must distinguish "SDK present" from "SDK collected data".
---

# 第三方 SDK 与隐私采集分析

版本：1.0.0（风险族 `sdk_privacy`）

## 适用场景

- 「这个应用集成了哪些 SDK」「有没有广告/统计/推送 SDK」。
- 「SDK 会不会上传我的数据」「隐私清单里申报了什么」。
- 生成/核对 SBOM（CycloneDX、SPDX）中的组件身份。
- 对比两个版本的 SDK 增减。

**不适用**：推断 SDK 的实际调用路径（静态只能到能力级）；判定恶意（SDK 存在不是恶意）。

## 输入要求

1. 报告 JSON（schema 16）：`libraries`、`sbom`、`findings`、`coverage`、`secrets`（若已扫描）。
2. 识别数据源版本：`rulesVersions.libchecker` 或 `libraries.dataVersion`。
3. 可选：`report.extras.sbom` 导出（CycloneDX 1.5 / SPDX 2.3）。

## 执行流程

1. 读 `libraries`：注意它在**没识别到 SDK 时整块不出现**——缺失要写「未识别」，不能写「没有 SDK」。
2. 区分识别方式（`Component.identification`）：
   - `ruleMatch`（LibChecker 规则命中）：证明包/组件名存在，不证明代码执行；
   - `dexPackage`：DEX 包名命中；
   - `frameworkBundle`（iOS）：嵌套 bundle 存在；
   - 没有识别数据时标「未知」，不默认成规则命中。
3. 按 `Component.confidence` 取上限：`low/medium` 只能 `CAPABILITY_ONLY`。
4. 隐私（iOS）：`PrivacyInfo.xcprivacy` 申报的类别与 `NSPrivacyCollectedDataTypes` 只说明**申报**；
   与二进制里的采集 API 同现才升到 `SUSPECTED`。申报缺失 ≠ 不采集。
5. 与 `secrets` 交叉：SDK 配置里出现 key 时用 `appinfotool-secrets` 的脱敏口径，不在此重复展开。
6. SBOM 输出：组件以 `purl` 为身份；同名不同版本必须分开；`licenses` 没数据时留空（当前无自动许可证来源）。

## 输出要求

```markdown
## 组件清单
| 组件 | 版本 | 识别方式 | 置信度 | 证据 |
## 隐私申报（iOS）
| 类别 | 是否申报 | 对应能力证据 |
## 结论
- CAPABILITY_ONLY / SUSPECTED / INSUFFICIENT + 依据
## 数据缺口
- 规则版本 / 未识别项 / licenses 缺失
```

## 禁止行为

- 禁止把「集成了某统计 SDK」写成「正在上传数据」。
- 禁止给 SDK 编造供应商或官网；没有就写「未收录」。
- 禁止把 SBOM 组件数当成「SDK 数」——组件包含原生库、DEX 包、嵌套 framework。
- 禁止使用报告之外的 `dataVersion` 或规则数量。
- 禁止声称许可证（`licenses` 当前无数据源）。

## 失败处理

- LibChecker 规则加载失败：报告 `libraries` 缺失原因，结论 `UNKNOWN`。
- SBOM 导出失败：退回读 `libraries`，说明降级。
- 报告 schema < 16：`libraries` 可能不存在，按旧契约读并标注。

## 证据不足处理

- 只有包名命中、无调用点 → `CAPABILITY_ONLY`。
- 隐私清单只有申报、无 API 证据 → `CAPABILITY_ONLY`（写「已申报，未证实采集」）。

## 禁止推断

- SDK 存在 ≠ 初始化 ≠ 采集 ≠ 上传。
- 隐私清单申报 ≠ 实际行为。
- 组件数量 ≠ 风险分。

## 验收条件

- 每个组件带识别方式与置信度；缺失写「未知」。
- 结论与置信度符合 `verdict-policy.md` 的降级规则。
- 至少给出规则版本与覆盖缺口。
