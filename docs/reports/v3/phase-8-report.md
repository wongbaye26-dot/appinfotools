# 阶段 8 报告：F09 无头分析 / CLI（首版）

## 1. 目标

让 AppInfoTool 的核心分析可以脱离 Flutter 运行：给 CI、批量扫描与自动化
流水线一个可脚本化的入口，且**输出可被程序消费**（稳定 schema、稳定退出码）。

## 2. 交付物

| 路径 | 说明 |
| --- | --- |
| `packages/app_analysis/` | 纯 Dart 包：`HeadlessAnalyzer.analyze(path)` → `AnalysisOutcome` |
| `packages/app_analysis/bin/appinfotool_cli.dart` | 命令行入口：`--rules/--out/--compact/--quiet`，退出码 0/1/2 |
| `docs/contracts/appinfotool-cli-v1.schema.json` | 输出契约（JSON Schema） |
| `packages/app_analysis/README.md` | 用法、覆盖范围、明确不做的事 |
| `packages/app_analysis/test/pipeline_test.dart` | 3 条：真实夹具产出结构、缺失文件、`.ipa` 明确报错 |

## 3. 结构（`appinfotool.cli.v1`）

顶层：`schema/generatedAt/tool/file/platform/package/permissions/components/dex/nativeLibraries/signature/security/libraries`。

- `security`：`engineVersion`、`rulesVersion`、`findingCount`、`severityCounts`、`findings[]`（ruleId/severity/confidence/category/finding/evidence[]）、`coverage[]`、`limitations[]`。
- `libraries`：`dataVersion/identifiedSdks/native/components/dex/kotlin/compose`；未给规则文件时为 `null`（不是空对象）。
- `signature`：`schemes[]` + 每证书 subject/issuer/serialNumber/有效期/签名算法/密钥算法与位长/SHA-256/SHA-1/MD5；解析失败写 `failure`，不抛。

## 4. 与 GUI 的一致性（同一份包，同一台机器）

| 指标 | F-Droid 1.21.1 | FFUpdater 81.0.0 |
| --- | --- | --- |
| 发现数（GUI / CLI） | 31 / 31 | 20 / 20 |
| 权限数 | 29 / 29 | 16 / 16 |
| DEX 类数 | 18,821 / 18,821 | 5,081 / 5,081 |
| 识别 SDK 数 | 45 / 45 | 38 / 38 |
| 证书数 | 2（v2+v3） | 2（v2+v3） |

差异说明：GUI 的 harness 会额外跑敏感信息、调用图等阶段，这些**不在** CLI 首版。

## 5. 实现要点

- 复用 `ApkReader.parse()`（清单 + `resources.arsc`）与 `AndroidSecurityAudit.audit`，
  因此发现与覆盖的判据与 GUI 相同，不另写一套规则。
- XAPK/APKM 在外层归档里找 `base.apk`，对内层做分析；`.ipa` 明确拒绝（见 §7）。
- 原生库按大小取前 16 个（`maxNativeLibraries`），并在 `nativeLibraries` 里列出全量路径与大小。
- label 是 `@res/0x…` 时用同一份 `resources.arsc` 解析；解析不到保留原始引用，不猜名字。

## 6. 实测

- `dart run packages/app_analysis/bin/appinfotool_cli.dart /tmp/fdroid.apk --out …`：11.9 MB，分析 2,546 ms。
- FFUpdater：4.96 MB，分析 868 ms。
- `dart test packages/app_analysis`：3 passed。

## 7. 限制（如实列出）

1. `.ipa` 已接入首版：静态事实（bundle/名称/版本/URL scheme/隐私用途声明/框架/证书链），
   **不做签名验证**；iOS 安全审计（Entitlements 规则）仍只在 GUI 侧。
2. CLI 不含敏感信息、调用图、SBOM、Profile/自定义规则——这些仍依赖 GUI 侧实现。
3. 报告渲染（Markdown/HTML）依赖 Flutter 的 `Translations`，CLI 输出独立 schema；两者**字段语义一致、文件格式不同**。
4. `libraries` 需要 LibChecker 规则 JSON；没找到时为 `null`，不假装「0 个 SDK」。
5. Windows/Linux 未实机验证；仅在本机 macOS 上跑过。

## 8. 命令与提交

```bash
cd packages/app_analysis && dart test
dart analyze packages/app_analysis
dart run packages/app_analysis/bin/appinfotool_cli.dart /tmp/fdroid.apk --out /tmp/x.json
```

## 9. 结论

CLI 首版**可用**：在真实包上与 GUI 的关键数字一致，退出码与 schema 稳定。
F09 整体仍为 🟡：`.ipa`、报告格式统一、Windows/Linux 验证未完成。

## 附：CLI 输出格式（2026-11-28 补）

- `--format json`（默认）：`appinfotool.cli.v1` 契约。
- `--format report`：与 GUI 报告同一 schema（v14）的结构；CLI 未产出的分节在
  `unavailableSections` 显式列出，映射表见 `docs/contracts/cli-report-alignment.md`。
- `--format sarif`：SARIF 2.1.0；`artifactLocation` 只指向包文件，包内位置进
  `properties.location`，不编造源码行号。
- `--format markdown`：六节人读报告（签名 / 权限 / 发现 / 覆盖 / 库识别 / 限制），
  标签固定英文以保证 CI 日志可检索；表格转义竖线、折叠换行。

