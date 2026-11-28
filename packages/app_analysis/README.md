# app_analysis：无头分析（CLI）

不启动 Flutter、不依赖 `dart:ui`，直接调用 `apk_parser` / `analysis_model`
产出机器可读 JSON（`appinfotool.cli.v1`，契约见
`docs/contracts/appinfotool-cli-v1.schema.json`）。

## 用法

```bash
dart run packages/app_analysis/bin/appinfotool_cli.dart app.apk --out report.json
# 或在仓库外：
dart run packages/app_analysis/bin/appinfotool_cli.dart app.apk --compact --quiet
```

选项：`--rules <libchecker_v5.json>`、`--out <file>`、`--compact`、`--quiet`。

退出码：`0` 成功；`1` 分析失败；`2` 用法错误。

## 覆盖范围

- 清单：包名、版本、SDK、权限、组件
- 安全审计：与 GUI 相同引擎（`AndroidSecurityAudit`），含发现、覆盖与限制
- 库识别：LibChecker 规则（需规则 JSON；无规则时 `libraries` 为 `null`）
- 签名：v2/v3/v3.1 证书字段（与 GUI 同一套 `parseApkSigningBlock` + `X509Parser`）
- 输入格式：`.apk`（XAPK/APKM 会自动取内层 `base.apk`）

## 明确不做

- `.ipa`：无头入口尚未接（GUI 已支持），CLI 会以退出码 1 明确报错
- 敏感信息扫描、调用关系、SBOM、报告渲染：仍只在 GUI 侧（报告渲染依赖 Flutter）
- 资源 label 解析：读不到时保留 `@res/0x…` 原始引用，不猜名字
