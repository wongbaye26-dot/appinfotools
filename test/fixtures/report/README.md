# 报告黄金样本

`golden_gui.json` 是 GUI 报告的完整输出，用来给 CLI 侧做**形状对照**
（`packages/app_analysis/test/report_shape_parity_test.dart`）。只比键集与类型，
不比数值：报告里含时间戳与哈希，逐值比对会天天红。

## 生成命令

```bash
flutter test tool/golden/report_golden_test.dart
```

输入是 `test/fixtures/apk/signed-v2-v3.apk`（已入库、内容固定），
`generatedAt` 固定为 `2026-11-29T12:00:00Z`，因此同一份代码重复生成结果一致。

## 什么时候要重新生成

- 报告 schema 升版（新增/改名顶层键）
- 有意修改分节结构

重新生成后请同时看 `report_shape_parity_test` 是否变红 —— 红了说明 CLI 侧还没跟。
