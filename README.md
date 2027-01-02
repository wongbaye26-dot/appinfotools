<p align="center">
  <img src="docs/assets/icon_512.png" width="112" alt="AppInfoTool">
</p>

<h1 align="center">AppInfoTool</h1>

<p align="center">
  把安装包拆开给你看 —— 解析、安全线索、库与 SBOM、签名、对比、装到设备上。
  <br>
  Android APK / XAPK / APKM / APKS / AAB · iOS IPA · macOS / Windows / Linux
</p>

<p align="center">
  <a href="https://github.com/wongbaye26-dot/appinfotools/releases/latest"><b>下载</b></a>
  ·
  <a href="https://github.com/wongbaye26-dot/appinfotools/issues">问题反馈</a>
  ·
  <a href="docs/audit/APPINFOTOOL_3.1.0_RELEASE_ACCEPTANCE.md">验收记录</a>
  ·
  <a href="README_en.md">English</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Flutter-Dart-02569B?style=flat-square&logo=flutter" alt="Flutter">
  <img src="https://img.shields.io/badge/macOS%20%7C%20Windows%20%7C%20Linux-3.1.0--rc.22-blue?style=flat-square" alt="Platforms">
  <img src="https://img.shields.io/badge/report%20schema-v16-6E56CF?style=flat-square" alt="Schema v16">
  <img src="https://img.shields.io/badge/tests-3%2C372%20passing-3DDC84?style=flat-square" alt="Tests">
  <img src="https://img.shields.io/badge/License-MIT-green?style=flat-square" alt="MIT">
</p>

---

**AppInfoTool** 是一个本地优先的应用包检查器。拖进一个 `.apk` 或 `.ipa`，它会把清单、权限、组件、签名、原生库、第三方 SDK、网络线索和风险判定摊开在同一套界面里；需要证据时导出 JSON / Markdown / HTML，需要装到手机上时直接走 adb 或 libimobiledevice。

它不执行样本、不联网分析、不把「没查到」说成「没问题」。所有结论都能回到一个文件条目或一条规则 id。

> 基于 [huanfeng/ApkInfoTool](https://github.com/huanfeng/ApkInfoTool) 继续开发：重做了界面与信息架构，补齐 iOS 与安全分析，加入了报告契约、SBOM、CLI 与离线漏洞匹配。

<p align="center">
  <img src="docs/prototypes/ui-redesign-v4/renders/00-gallery.png" width="900" alt="界面（V4 设计稿）">
  <br>
  <sub>界面设计稿（V4 · Paper & Signal）。实际界面以各平台构建为准。</sub>
</p>

## 能做什么

| 领域 | 能力 |
|---|---|
| **解析** | 清单与资源（AXML / `resources.arsc` / 二进制 plist / proto 清单）、DEX、ELF、Mach-O、`Assets.car`、APK Signing Block —— 纯 Dart 实现，无外部工具也能读出大部分字段 |
| **安全** | Android 47 条 / iOS 44 条规则；P0–P3 + `UNKNOWN` 分级；每条发现带证据、位置与建议；覆盖度逐维度标注（已覆盖 / 部分 / 未覆盖 / 不适用） |
| **证据链** | Finding → Evidence → Artifact → LoadGraph：能回答「这条结论来自哪个文件条目、哪段 DEX 字符串、哪次调用」 |
| **权限** | Android 逐权限官方说明、`protectionLevel` 原始位掩码与 24 个标志位、五档风险；iOS 23 类 `NS*UsageDescription` 与风险分级，并对照「声明了但代码没调用」 |
| **库识别 / SBOM** | LibChecker-Rules 3053 条（`dataVersion 50`）+ 197 个 SVG 图标；组件清单可导出 **CycloneDX 1.5** / **SPDX 2.3**；包内 Maven `pom.xml` / npm `package.json` / PyPI `METADATA` 的许可证声明进入组件与 SBOM（声明不等于法律结论）；规则支持离线导入上游 `portable-v5.zip` |
| **隐私** | iOS `PrivacyInfo.xcprivacy`（含必需理由 API）、权限声明与 API 调用的双向对照；Android 敏感数据线索与 SDK 隐私画像 |
| **敏感信息** | 归档内文本条目的密钥 / Token / 私钥扫描，默认只写脱敏值与哈希；查看明文需要显式操作 |
| **网络线索** | 静态提取域名 / IP / URL / WebSocket；对 DEX / Mach-O 字符串做 base64 / base64url / hex / 反转单层解码，产出带编码方式与来源的「解码候选」（只是候选，不代表运行时访问） |
| **调用关系** | Android DEX 类级调用图（类数 / 调用点 / 出度 Top / 敏感 API 命中），支持类到类的 2–4 跳静态路径查询（上限 6 跳，简单路径 + 预算截断）；iOS ARM64 主可执行文件 BL/B 直接调用与敏感符号 |
| **签名** | 不装 Java 也能读证书：v1 PKCS#7、v2 / v3 / v3.1 Signing Block；DN、序列号、有效期、算法与位数、SHA-256 / SHA-1 / MD5 指纹；有 `apksigner` / `codesign` 时才做真验签，缺失显示「无法确认」 |
| **对比** | 两个包的结构化差异：字段级 + 权限 / 组件 / 原生库 / 域名等集合级，三态呈现（有 / 无 / 未读到），可导出 Markdown / HTML / JSON |
| **批量分析** | 多选或拖入多个 APK / IPA，队列调用无头分析，汇总包名、版本、签名 SHA-256 与各严重度发现数；可停止 / 清空，导出 CSV / JSON / HTML；未产出安全审计的格式显示「未审计」；**同源聚类**按相同签名证书 / 包名分组（同包名不同签名会标记），导出带组号 |
| **安装** | Android：USB / 无线配对、分包选择、覆盖 / 降级 / 测试包 / 先卸载；iOS：`ideviceinstaller` 安装 / 卸载 / 列出已装应用 |
| **报告** | `schema v16`：字段三态、Finding/Evidence、覆盖、限制项（`{code, text}`）、权限分级、库识别、证书、SBOM 组件、离线漏洞匹配；Markdown / JSON / HTML |
| **CLI** | 无头分析，支持 `json` / `report` / `sarif` / `markdown` / `cyclonedx` / `spdx`，以及 `--secrets`、`--call-graph`、`--vuln`、`--ai`；`--fail-on` / `--baseline` 做 CI 门禁（发现达到阈值退出码 3，基线只报新增或升级） |
| **界面** | 概览 / 分析（Android 11 个 Tab、iOS 11 个 Tab）/ 批量分析 / 版本对比 / 安装 / 设置；明暗主题；6 种语言完整覆盖 |

## 支持格式

| 平台 | 格式 | 说明 |
|---|---|---|
| Android | `.apk` `.xapk` `.apkm` `.apks` | 完整解析；分包归档的元数据与图标优先走内置解析器，失败才回落 `aapt2` |
| Android | `.aab` | 从 proto 清单读权限、特性、组件、`compileSdk`；**不展示签名与库识别**（AAB 没有可验证签名，DEX 布局也不等同 APK），不提供安装入口 |
| iOS | `.ipa` | Bundle、Info.plist、框架、签名与描述文件、隐私声明、Mach-O、`Assets.car` 图标 |

## 下载

| 平台 | 文件 |
|---|---|
| macOS | `AppInfoTool-<版本>-macOS-universal.dmg`（Intel + Apple Silicon） |
| Windows | `AppInfoTool-<版本>-Windows-x86_64-Setup.exe` / `.zip`（免安装） |
| Linux | `AppInfoTool-<版本>-Linux-x86_64.AppImage` |

当前是 **3.1.0-rc.22 候选版**：分析能力完整，但 Windows / Linux 实机验收与 iOS 真机安装仍需在目标机器上确认，见 [验收记录](docs/audit/APPINFOTOOL_3.1.0_RELEASE_ACCEPTANCE.md)。

**macOS** 发布包为 ad-hoc 签名。首次打开若被 Gatekeeper 拦截，右键 →「打开」，或：

```bash
xattr -dr com.apple.quarantine "/Applications/AppInfoTool.app"
```

**Windows** 安装版使用 Inno Setup，可选安装语言与文件关联；免安装版启动时自行登记用户级关联（`HKCU`，无需管理员）。程序不会篡改 `UserChoice`，是否设为默认由系统决定。

## 快速上手

1. 打开程序，把包拖进窗口（或点「打开文件」）。
2. 概览页看身份与风险概况；点「分析」进入详情。
3. 在 Tab 间切换：清单 / 组件 / 权限 / 库识别 / SBOM / 安全 / 敏感信息 / 签名 / 文件 / 诊断。
4. 需要留证：`导出报告`（Markdown / JSON / HTML），或从 SBOM 面板直接导出 CycloneDX / SPDX。
5. 需要上机：切到「安装」，USB 或无线连设备后安装，日志在同页。
6. 改名：概览页页头「重命名文件」（按应用名 + 版本生成默认名，APK 与 IPA 都支持）。

## CLI

```bash
cd packages/app_analysis
dart run bin/appinfotool_cli.dart <包路径> [选项]
```

| 选项 | 说明 |
|---|---|
| `--format <fmt>` | `json`（`appinfotool.cli.v1`）/ `report`（与 GUI 同一 schema v16）/ `sarif` 2.1.0 / `markdown` / `html`（自包含页面）/ `cyclonedx` 1.5 / `spdx` 2.3 |
| `--out <路径>` | 写入文件；缺省 stdout |
| `--rules <路径>` | LibChecker 规则；缺省自动探测 `assets/libchecker/libchecker_v5.json` |
| `--secrets` | 扫描文本条目里的敏感信息（只写脱敏值） |
| `--call-graph` | 类级调用关系摘要（Top 30 + 敏感 API 命中 + 1 跳上游） |
| `--vuln <file>` | 用本地 OSV 库（JSON / NDJSON）匹配 Maven / npm / PyPI 坐标 |
| `--ai` | 运行 AI 研判（证据包 → 模型 → 引用校验），需要 `--ai-key` 或 `APPINFOTOOL_AI_KEY` |
| `--ai-provider` / `--ai-model` / `--ai-base-url` | 服务商与端点（openai / deepseek / gemini / compatible） |
| `--ai-format` / `--ai-out` / `--ai-lang` | `json`、`markdown` 或 `html`；`--ai-lang zh/en` 控制报告语言（默认 zh）|
| `--compact` / `--quiet` | 不缩进 / 不打印摘要 |
| `--fail-on <级别>` | CI 门禁：`p0` / `p1` / `p2` / `p3` / `any`，命中阈值时退出码 3（用法错误 2，输入错误 1） |
| `--baseline <file>` | 配合 `--fail-on`：只把相对基线新增或升级的发现算作违规 |

`--ai` 的例子：

```bash
APPINFOTOOL_AI_KEY=sk-... dart run bin/appinfotool_cli.dart app.apk \
    --secrets --ai --ai-provider deepseek --ai-format markdown --ai-out ai.md
```

AI 输出只含脱敏值与稳定 id；证据不足时 CLI 打印拒绝结论（退出码仍为 0，避免脚本把「拒绝」当成网络错误重试）。

预算：`--secrets` 最多 200 条文本、单条 512 KiB、合计 8 MiB，超出计入 `skippedByBudget`，不会静默截断。

## 设计原则

- **三态，不编造**：字段值区分「已提取 / 不存在 / 不支持 / 失败」，界面各有呈现；`UNKNOWN` 与低风险严格分开。
- **结论可回放**：每条发现都挂着证据 id；报告里能一路查回文件条目与规则。
- **本地优先**：分析不上传、不联网；唯一出网是「设置里显式下载 aapt2 / apksigner」与用户主动点开的外链。
- **不可信输入先验边界**：归档解压有预算，解析器有深度上限与环检测，超限标 `partial` 并给出比例。
- **宁可不支持，也不猜**：解不了的模式报稳定错误码（例如 `Assets.car` 的 deepmap2、`bvx1`），不返回「看起来像」的结果。
- **签名只认受信任工具的明确结论**：工具缺失 ≠ 签名无效。

## 已知限制

| 限制 | 说明 |
|---|---|
| `Assets.car` 出图率约 50% | 剩余是 deepmap2 多平面变体（`0x02` / `0x03`），四种还原方式都用已知像素样本验证过、均不成立，故不实现 |
| 静态分析看不到运行时加载的代码 | `DexClassLoader` 加载的内容不在归档里，该部分进「覆盖不足」 |
| 大包有扫描预算 | 超预算的维度标 `partial` 并给出比例（如「266 个原生库，只扫了 24 个」） |
| iOS 安装需要「为这台设备签过」 | 企业签 / Ad-Hoc 可用；App Store 包与砸壳包装不上，`ideviceinstaller` 的报错会原样留在日志里 |
| 签名验证依赖外部工具 | 未装 `apksigner` / `codesign` 时显示「无法确认」 |
| Windows 缩略图处理器需手动启用 | 默认关闭，设置里开启后才写 `HKCU`；运行时效果需在 Windows 上确认 |
| 候选版未做全平台实机验收 | Windows / Linux / iOS 真机的安装、缩放、缩略图等项仍需人工确认 |
| **Windows 最大化窗口会闪退** | 上游嵌入器缺陷 [flutter#192220](https://github.com/flutter/flutter/issues/192220)，与项目代码无关；rc.16 起实验性屏蔽 UIA（未实机确认），暂用默认窗口尺寸或手动拖大，详见 [docs/known-issues/WINDOWS_MAXIMIZE_CRASH.md](docs/known-issues/WINDOWS_MAXIMIZE_CRASH.md) |

## 从源码构建

需要 Flutter（stable）与平台工具链。

```bash
git clone https://github.com/wongbaye26-dot/appinfotools.git
cd appinfotools

flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run -d macos      # windows / linux
```

发布构建：

```bash
flutter build macos --release --dart-define=GIT_COMMIT=$(git rev-parse --short HEAD)
flutter build windows --release
flutter build linux --release
```

macOS 一键构建 + 签名校验 + DMG：`tool/build_macos.sh`。

### 验证

```bash
flutter analyze
dart format --output=none --set-exit-if-changed lib test packages tool
flutter test                       # 2,329 passed / 25 skipped
for pkg in packages/*/; do (cd "$pkg" && dart analyze && dart test); done
python3 -m unittest tool/acceptance/test_run_acceptance.py
```

真实样本门禁：把 APK / IPA 放进 `samples/`（或设置 `APPINFOTOOL_SAMPLES`），tag 的 CI 会真实执行 E2E；没有样本时发布会被阻断，而不是「跳过算通过」。CI 另外用两份公开 APK（F-Droid、FFUpdater）按 `test/samples/manifest.json` 校验哈希与关键发现。

## 项目结构

```
lib/                     应用层（页面、Provider、UI 组件、i18n）
packages/
  analysis_model/        平台中立模型 + 报告契约（schema v16）
  archive_safety/        不可信 ZIP 的安全原语（预算、结构校验）
  apk_parser/            Android 解析（AXML / ARSC / DEX / ELF / Signing Block）
  ipa_parser/            iOS 解析（Mach-O / Assets.car / LZFSE / 描述文件）
  app_analysis/          无头分析流水线与 CLI
  app_icon_extractor/    无 Flutter 依赖的图标提取
windows/thumbnail/       资源管理器缩略图处理器（COM DLL + 子进程）
tool/                    构建、基准、验收脚本、规则同步
test/fixtures/            夹具（来自公开工具与真实产物，不手拼字节）
docs/                    审计、契约、架构说明与设计稿
```

## 文档

- [3.1.0 验收记录（GO / NO-GO 与证据）](docs/audit/APPINFOTOOL_3.1.0_RELEASE_ACCEPTANCE.md)
- [3.1.0 完成度审计（2026-12-17）](docs/audit/APPINFOTOOL_3.1.0_COMPLETENESS_AUDIT_2026-12-17.md)
- [V3 验收记录（GO / NO-GO 与证据）](docs/audit/APPINFOTOOL_V3_RELEASE_ACCEPTANCE.md)
- [分析架构](docs/architecture/APPINFOTOOL_V3_ANALYSIS_ARCHITECTURE.md)
- [报告契约（v16）](docs/contracts/analysis-report-v16.schema.json)
- [实机验收脚本](tool/acceptance/README.md)

## 参与贡献

欢迎 issue 与 PR。解析器或安全规则相关的改动，请附可复现的样本与验证方式（哪个工具、哪个版本、期望值是什么）。提交前请确保 `flutter analyze`、`dart format` 与相关测试通过。

## 致谢

- 原始项目：[huanfeng/ApkInfoTool](https://github.com/huanfeng/ApkInfoTool)（MIT）
- 库识别规则：[LibChecker-Rules](https://github.com/LibChecker/LibChecker-Rules)（Apache-2.0），规则与图标随包内置
- 本项目：[wongbaye26-dot/appinfotools](https://github.com/wongbaye26-dot/appinfotools)

## 开源协议

- 原始项目：[huanfeng/ApkInfoTool](https://github.com/huanfeng/ApkInfoTool)（MIT）
- 库识别规则：[LibChecker-Rules](https://github.com/LibChecker/LibChecker-Rules)（Apache-2.0），规则与图标随包内置
- 本项目：[wongbaye26-dot/appinfotools](https://github.com/wongbaye26-dot/appinfotools)

代码以 [MIT License](LICENSE) 发布，继承原始项目的版权声明（Copyright © 2024 huanfeng）。
