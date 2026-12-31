# app_analysis：无头分析（CLI）

不启动 Flutter、不依赖 `dart:ui`，直接调用 `apk_parser` / `analysis_model`
产出机器可读 JSON（`appinfotool.cli.v1`，契约见
`docs/contracts/appinfotool-cli-v1.schema.json`）。

## 支持的格式

| 格式 | 结果 |
| --- | --- |
| `.apk` | 完整：清单、权限、组件、DEX、原生库、签名、安全发现、库识别 |
| `.xapk` / `.apkm` | 取包内 `base.apk`，同上（不分析分包差异） |
| `.aab` | 清单事实：包名/版本/权限/特性/组件/compileSdk/DEX 与原生库计数；**无签名、无安全审计、无库识别**（AAB 没有签名块） |
| `.ipa` | 静态事实：bundle id/名称/版本/最低系统/URL Scheme/隐私用途/框架/描述文件证书链；**不做签名验证、不含安全发现** |

## 输出格式

| 格式 | 参数 | 用途 |
| --- | --- | --- |
| JSON（默认） | `--format json` | 自有流水线、报告归档 |
| SARIF 2.1.0 | `--format sarif` | GitHub Code Scanning / 任何 SARIF 消费者 |
| Markdown | `--format markdown` | 人读报告（CI 日志、工单粘贴）；标签固定英文以保证可检索 |

SARIF 的 `locations` 指向**包文件本身**，包内位置放在 `properties.location`
（清单条目 / DEX 类）。静态分析没有源码行号，这里不编造 `region`。
级别按引擎严重度映射（p0/p1 → `error`、p2 → `warning`、p3/info/unknown → `note`）；
规则的修复建议进 `help`，结果带 `partialFingerprints`（发现项指纹）与
`properties` 里的建议 / 局限 / 编码 / 证据来源，便于 Code Scanning 展示与跨运行跟踪。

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
- 输入格式：`.apk`（XAPK/APKM 会自动取内层 `base.apk`）、`.ipa`
- `.ipa`：只读静态事实（bundle id/名称/版本/最低系统/URL scheme/隐私用途声明/
  嵌套框架/`_CodeSignature` 与描述文件里的证书链），**不做签名验证**

## 明确不做

- iOS 安全审计（Entitlements/隐私规则）：仍只在 GUI 侧
- 敏感信息扫描、调用关系、SBOM、报告渲染：仍只在 GUI 侧（报告渲染依赖 Flutter）
- 资源 label 解析：读不到时保留 `@res/0x…` 原始引用，不猜名字

## CI 示例

- `docs/ci/github-actions.yml`：扫描 + 上传 SARIF 到 Code Scanning。
- `docs/ci/gitlab-ci.yml`：JSON + `jq` 门禁（high/critical 计数大于 0 即失败）。
