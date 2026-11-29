# 实机验收脚本

在 Windows 11 / Ubuntu 24.04 / macOS 上跑一遍**能自动化**的验收项，剩下的逐条问人，
最后产出一份带证据的 `report.md` + `report.json`。

对应清单：`docs/audit/APPINFOTOOL_2.11.1_MANUAL_ACCEPTANCE.md`。
脚本**不能**替代人工判断（七 Tab 渲染、缩放是否溢出、缩略图在资源管理器里长什么样），
它只保证：能机械检查的部分不会因为手工抄写出错，人工项会被强制记成
「通过 / 失败 / 未执行」——未执行不会折算成通过。

## 快速开始

### Windows 11

1. 下载 `AppInfoTool-<版本>-Windows-x86_64.zip`，解压到任意目录（**不要**用
   `Setup.exe` 当 `--artifact`，那是安装器，脚本会拒绝）。
2. 安装 Python 3（`winget install Python.Python.3`）或确认 `py -3` 可用。
3. 在该目录打开 PowerShell：

```powershell
python tool\acceptance\run_acceptance.py --artifact .\AppInfoTool.exe `
    --version 3.0.0-rc.1 --expect-sha256 <发布页给出的 SHA-256> `
    --thumbnail-selftest .\AppInfoToolThumbnailSelfTest.exe `
    --export-json "$env:USERPROFILE\Downloads\report.json"
```

4. 按提示逐条回答 `y / n / 回车`。
5. 把 `acceptance-windows-*/` 整个目录带回。

### Ubuntu 24.04

```bash
chmod +x AppInfoTool-*-Linux-x86_64.AppImage
./tool/acceptance/run_acceptance.sh \
    --artifact ./AppInfoTool-3.0.0-rc.1-Linux-x86_64.AppImage \
    --version 3.0.0-rc.1 --export-json ~/report.json
```

Wayland 与 X11 各跑一次（脚本会记录 `XDG_SESSION_TYPE`），报告分开放。

### macOS（含 iOS 真机项）

```bash
./tool/acceptance/run_acceptance.sh --artifact /Applications/AppInfoTool.app \
    --version 3.0.0-rc.1
```

## 自动检查了什么

| 编号 | 检查 | 失败意味着 |
| --- | --- | --- |
| A1 | 产物类型（按 magic 判断）、SHA-256、大小 | 下载损坏或被替换 |
| A2 | 启动后 15 秒内不退出 | 启动即崩，P0 |
| A3 | 文件关联（Windows 注册表 / Linux `gio mime`） | 双击包打不开 |
| A4 | Windows 缩略图自检程序（可选，需显式传入） | 资源管理器不显示图标 |
| A5 | 导出的报告 JSON（版本 16 / 必需键 / findings 与 coverage 形状） | GUI 与契约漂移 |

人工项覆盖：窗口尺寸与七个 Tab、外观与缩放、解析（APK/XAPK/IPA/损坏包）、
导出三种格式、adb 安装与三个勾选、iOS 真机安装、日志与缓存操作。
完整条文见 `run_acceptance.py` 里的 `MANUAL_CHECKS`。

## 结论怎么算

- 任一检查 `FAIL` → **NO-GO**
- 没有失败，但有人工项没答 → **INCOMPLETE**（不是通过）
- 全部 `PASS`（`SKIP` 表示该平台不适用）→ **GO**

退出码：`0` GO，`1` NO-GO，`2` INCOMPLETE。CI/脚本可以直接用退出码卡发布。

## 产物

```
acceptance-<平台>-<时间戳>/
├── report.md      # 人读：结论、环境、逐项结果、失败详情
├── report.json    # 机读：同一份内容
└── logs/          # 启动前后 10 分钟内修改过的应用日志副本
```

## 已知边界

- 脚本不驱动 GUI：Flutter 桌面端没有可用的跨平台 UI 自动化，硬做出来的
  「点击成功」证明不了渲染正确。
- 不替用户导出报告：`--export-json` 需要先在应用里导出一次，避免脚本伪造证据。
- Linux 上若 `gio` 不可用，A3 记为 `SKIP`，不算通过。
- `--non-interactive` 只用于 CI 冒烟：人工项会全部变成 `UNVERIFIED`，
  结论最多 `INCOMPLETE`——这正是我们想要的行为。

## 自测

```bash
python3 -m unittest tool/acceptance/test_run_acceptance.py
```

CI 的 Quality job 会跑这份自测；脚本自己判错会把不合格的构建标成 GO，
比没有脚本更糟，所以它的判定逻辑必须有测试。
