# macOS 性能基线（3.1.0-rc.19 之后）

> **日期**：2026-12-20｜**环境**：macOS arm64，Flutter 3.50.2，`main @ fdd753b`
> **工具**：`tool/perf_probe_getapk_test.dart`、`tool/perf_probe_apk_test.dart`（均不进质量门禁）
> **⚠️ 结论仅 macOS**：Windows / Linux 未实测，不得把下面数字说成跨平台结论。

## 样本

| 样本 | 大小 | 来源 |
|---|---:|---|
| `狐⤷狸⊻视⭏频⧙8-v3.20.apk` | 9.6 MB（10,092,238 B） | 本机 `~/Downloads`（不进仓库） |
| `天⑄美-v3.20.apk` | 9.7 MB（9,666,123 B） | 本机 `~/Downloads`（不进仓库） |

## getApkInfo 端到端（用户实际等待）

`perf_probe_getapk_test.dart`，样本 1 连测 3 次：

| 指标 | 第 1 次 | 第 2 次 | 第 3 次 |
|---|---:|---:|---:|
| total | 1677 ms | 1617 ms | 1708 ms |
| worker | 1278 ms | 1250 ms | 1346 ms |
| icon | 165 ms | 144 ms | 132 ms |
| spawn+transfer | 234 ms | 223 ms | 230 ms |
| 三种哈希（3 isolate 并行） | 466 ms | 471 ms | 479 ms |

样本 2（1 次）：total **1708 ms**（worker 1343 / icon 134 / spawn+transfer 231），哈希 446 ms。

worker 内部分段（样本 1 第 1 次）：

```
open=114 parse=241 dex=174 resources=55 facts=40 scan=374 native=6 audit=274
```

`scan`（方法扫描 + 字符串线索 + 封签并行）与 `audit` 仍是最大两块，合计约占
worker 的一半。

## 解析流水线各阶段（不含图标与 isolate 传输）

`perf_probe_apk_test.dart`：

| 阶段 | 样本 1 | 样本 2 |
|---|---:|---:|
| 1. 打开归档 | 124.3 ms | — |
| 2. parse（manifest + arsc + 原生码） | 230.1 ms | — |
| 3. 资源表全量遍历（5081 项） | 26.2 ms | — |
| 4b. 读取全部 DEX 字节 | 170.2 ms | — |
| 4c. DEX 方法扫描 | 194.0 ms | — |
| 6. 加固线索扫描 | 52.1 ms | — |
| 6c. 加载链 | 126.8 ms | — |
| 8. 安全审计（DEX 字符串 95.2 + DEX 结构 78.5 + 原生符号 19.5） | 263.9 ms | — |
| ★ 端到端（open → 审计 → 环检测） | **620.9 ms** | **753.8 ms** |

## 与历史数字的关系（为什么不是 A/B）

- `docs/plans/2026-11-26-parse-performance-parallel-scan.md` 记录的 374 ms
  是 **9.2 MB 的 `217_0919155004.apk` + Flutter 3.47.7** 下的数字；样本与引擎
  都不同，不能与上表直接相减当「退化」。
- 原计划的 v2.11.0 A/B 本次**未完成**：`git worktree` 检出 `v2.11.0` 后
  `flutter pub get` 在当前 Flutter 3.50.2 下解析失败（`freezed` 约束冲突）。
  要补 A/B 需要一套能解析 v2.11.0 依赖的环境（旧 Flutter SDK 或临时放宽
  dev 依赖），本次未做，避免用「不同样本 / 不同引擎」的数字冒充 A/B。

## 后续对比时怎么用

- 同一台机器、同一份样本、同一 Flutter 版本，用同样两条命令各跑 3 次取中位数：
  ```bash
  NO_PROXY=127.0.0.1,localhost,::1 PERF_APK=<样本> \
    flutter test tool/perf_probe_getapk_test.dart
  NO_PROXY=127.0.0.1,localhost,::1 PERF_APK=<样本> \
    flutter test tool/perf_probe_apk_test.dart
  ```
- 本机噪声约 ±5–10%（样本 1 三次 total 1617–1708 ms），小于 10% 的差异不要下结论。
- 该基线是 **macOS 基线**；Windows 的对应数字需要 Windows 实机按同一命令补齐。
