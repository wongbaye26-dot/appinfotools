# V3 阶段 3 报告：隐私与 SDK 清单（F02）与 SBOM（F03）

状态：**完成**（3.2 的身份来源已接通；3.6 的官方 schema 校验留作后续）

## 1. 目标

- F02：把「权限风险 / SDK / iOS 用途声明」聚合为可解释的隐私视图。
- F03：从同一份组件身份导出 CycloneDX 1.5 与 SPDX 2.3。

## 2. 主要变更

| 模块 | 文件 | 说明 |
| --- | --- | --- |
| 隐私聚合 | `lib/utils/privacy_inventory.dart` | 权限风险计数、高敏条目、iOS 用途键、SDK 计数（注入式） |
| 隐私 UI | `lib/widgets/privacy_summary_card.dart` | 概览 Tab 卡片：风险芯片 + 前 6 条高敏权限 |
| 组件归一化 | `lib/utils/component_catalog.dart` | `LibraryReport → Component`（ruleMatch / low） |
| iOS 身份 | `lib/utils/ios_component_catalog.dart` + `lib/ipaparser/ipa_analysis.dart` | 嵌套 bundle 在解析期记录 `CFBundleIdentifier` / `CFBundleShortVersionString` |
| CycloneDX | `lib/utils/sbom_builder.dart` | 组件、稳定序列号、命中证据 properties |
| SPDX | `lib/utils/spdx_builder.dart` | SPDX 2.3 JSON、`CONTAINS` 关系、稳定 namespace |
| 导出 | `lib/widgets/export_report_dialog.dart` | 新增 SBOM / SPDX 两种格式，共用组件列表 |

## 3. 公开接口

```dart
PrivacyInventory.collect({result, infoPlist, libraries})
ComponentCatalog.fromLibraryReport(libraries, artifactPath:)
IosComponentCatalog.fromNestedBinaries(binaries, artifactPath:)
SbomBuilder.fromComponents(components) / buildCycloneDx(...)
SpdxBuilder.build(...) / toJsonString(...)
```

## 4. 关键决策

1. **一份身份，两个格式**：SBOM 与 SPDX 都从 `List<Component>` 生成，purl/SPDXID 同源；避免同一个包导出两份互相矛盾的清单。
2. **规则命中不冒充坐标**：LibChecker 命中标 `confidence.low` + `ruleMatch`；没有版本就不写 `version`，没有许可证就 `NOASSERTION`。
3. **iOS 身份在解析期取**：`Info.plist` 已在嵌套解析时读取，顺手记录 id/版本，导出时不再回读归档。
4. **隐私卡不重复 SDK 列表**：SDK 明细留在库识别 Tab，卡片只给数量与入口，避免两个不同步的列表。
5. **不写 `vulnerabilities`**：离线、无漏洞库（F08 才做）；空数组会被读成「扫过、0 漏洞」。

## 5. 兼容性

- 报告 schema 仍为 v12（本阶段未改报告结构，只新增导出格式）。
- `IosNestedBinary` 新增两个可空字段，旧构造与旧测试不受影响。
- 无新增依赖。

## 6. 测试

| 层 | 结果 |
| --- | --- |
| 根 `flutter test` | **2048 passed / 20 skipped** |
| `flutter analyze` | No issues found |

新增：隐私 inventory 3、隐私卡 2、组件归一化 2、SPDX 3、iOS 身份 3；SBOM 3（前一块）。

## 7. 限制

- `IosNestedBinary` 只覆盖**实际解析**的嵌套 bundle（上限 24）；超出部分没有身份，也不会出现在 SBOM 里。
- Android 组件全部来自规则命中，标签可读但不等同 Maven 坐标；同一 SDK 被两条规则命中时可能出现两个组件。
- SPDX 的许可证、下载地址一律 `NOASSERTION`；`filesAnalyzed: false`。
- 隐私卡在概览不加载库识别结果，Android 侧显示「SDK 清单见库识别」而不是数字（避免每次打开概览都扫 DEX）。

## 8. 未完成

- 3.6 官方 schema 校验（CycloneDX / SPDX 的 JSON Schema 需要引入校验器或快照）。
- SDK ↔ 权限 ↔ API ↔ 网络的关系图（依赖阶段 5 的 DEX 调用图）。
- SBOM 里可选的 `supplier` / `licenses`：没有可信数据源，未填。

## 9. 下一阶段

阶段 4：F05 深度差异（run 级、跨会话）与 F06 误报处置（基于本阶段的稳定 `componentId` / FindingFingerprint）。

## 10. 命令与提交

```
dart format lib test docs
flutter analyze
flutter test
```

提交：`c3f7c89`（SBOM）、`1d4ac04`（隐私概览）、`284e5f1`（组件归一化 + SPDX）、本阶段收尾提交。

## 11. 风险

- 组件身份依赖 label；LibChecker 上游改标签会导致 `componentId` 变化，历史 run 的组件无法直接对齐（需要在 F06 做映射或迁移）。
- iOS 框架数量上限（24）是**解析预算**，不是事实上限；报告必须写「未覆盖」，不能暗示只有 24 个。

## 12. 结论

阶段 3 达成出口条件：隐私视图可解释、组件身份统一、两种 SBOM 格式可导出。**建议进入阶段 4**。
