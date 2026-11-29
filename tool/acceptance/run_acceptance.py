#!/usr/bin/env python3
"""实机验收脚本：在 Windows / Linux / macOS 上跑完能自动化的检查，剩下的逐条问人。

为什么要这个脚本：`docs/audit/APPINFOTOOL_2.11.1_MANUAL_ACCEPTANCE.md` 里的检查项
有一半是机械的（产物哈希、能否启动、文件关联、导出 JSON 的 schema、日志落盘），
每次都靠人手工抄一遍既慢又容易漏。另一半（七 Tab 是否真的渲染正确、缩放有没有溢出）
**脚本判断不了**，只能问人——所以它不假装全自动：自动项给证据，人工项强制记录
「通过 / 失败 / 未执行」，未执行不会被折算成通过。

用法：

    python3 tool/acceptance/run_acceptance.py --artifact /path/to/AppInfoTool \
        --version 3.0.0-rc.1 --out acceptance-win11

    # Windows：--artifact 指向解压后的 AppInfoTool.exe（不要指向 Setup.exe）
    # Linux：--artifact 指向 .AppImage
    # macOS：--artifact 指向 .app 目录

退出码：0 = GO，1 = NO-GO（有失败），2 = 未完成（有人工项未执行）。

只用标准库：目标机器上不需要装 Python 依赖，Windows 自带 Python 3 或
`winget install Python.Python.3` 即可。
"""

from __future__ import annotations

import argparse
import datetime as _dt
import hashlib
import json
import os
import platform
import re
import shutil
import subprocess
import sys
import tempfile
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Callable

# 报告 schema 版本。导出的 JSON 必须等于它；不一致说明 GUI 与契约漂移了。
EXPECTED_REPORT_SCHEMA = 16

# 顶层必需键（与 docs/contracts/analysis-report-v16.schema.json 的 required 对齐）。
REQUIRED_REPORT_KEYS = (
    "reportSchemaVersion",
    "inputArtifact",
    "application",
    "coverage",
    "findings",
    "security",
)

STATUS_PASS = "PASS"
STATUS_FAIL = "FAIL"
STATUS_SKIP = "SKIP"  # 不适用（例如 Linux 上的 Windows 专有项）
STATUS_UNVERIFIED = "UNVERIFIED"  # 需要人，但人没答

MAX_LAUNCH_SECONDS = 15


# --------------------------------------------------------------------------- #
# 基础工具（都要能被单元测试直接调用，不依赖真实系统）
# --------------------------------------------------------------------------- #


def sha256_file(path: Path, chunk: int = 1 << 20) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        while True:
            block = handle.read(chunk)
            if not block:
                break
            digest.update(block)
    return digest.hexdigest()


def detect_artifact_kind(path: Path) -> str:
    """按内容判断产物类型，不信扩展名。

    目标机器上文件名常被浏览器改掉（`AppInfoTool (1).exe`），按 magic 判断
    才能给出「这个文件其实是 AppImage」这种可操作的结论。
    """
    if path.is_dir():
        if (path / "Contents" / "MacOS").is_dir():
            return "macos-app"
        if (path / "AppInfoTool.exe").is_file():
            return "windows-dir"
        return "unknown-dir"
    if not path.is_file():
        return "missing"
    with path.open("rb") as handle:
        head = handle.read(18)
    if head.startswith(b"\x7fELF"):
        # AppImage 也是 ELF，但有一个固定的 AppImage magic 偏移。
        try:
            with path.open("rb") as handle:
                handle.seek(8)
                if handle.read(3) == b"AI\x02":
                    return "appimage"
        except OSError:
            pass
        return "elf"
    if head.startswith(b"MZ"):
        return "pe"
    if head.startswith(b"\xcf\xfa\xed\xfe") or head.startswith(b"\xce\xfa\xed\xfe"):
        return "macho"
    return "unknown"


def normalize_version(text: str) -> str:
    """`v3.0.0-rc.1` / `3.0.0-rc.1` 统一成不带前缀的形式。"""
    return text.strip().lstrip("vV")


def check_export_json(path: Path, expected_schema: int = EXPECTED_REPORT_SCHEMA) -> list[str]:
    """检查导出的报告 JSON 是否满足契约的最低要求。

    返回问题列表，空列表代表通过。这里**不做完整 JSON Schema 校验**：
    目标机器上未必有仓库，搬一份校验器过来反而是第二份实现。只查
    「版本号对得上 + 必需键都在 + coverage/findings 形状没变」这三类会在
    实际使用中立刻暴露的漂移。
    """
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except OSError as error:
        return [f"读不到文件：{error}"]
    except json.JSONDecodeError as error:
        return [f"不是合法 JSON：{error}"]

    problems: list[str] = []
    if not isinstance(data, dict):
        return ["顶层不是对象"]

    version = data.get("reportSchemaVersion")
    if version != expected_schema:
        problems.append(f"reportSchemaVersion={version!r}，期望 {expected_schema}")

    for key in REQUIRED_REPORT_KEYS:
        if key not in data:
            problems.append(f"缺必需键 {key}")

    # v16 的 findings 是**数组**（每条含 id/severity/evidence），不是
    # `{items: []}` 的对象 —— 后者是早期草稿的形状，别把新版报告误判成坏。
    findings = data.get("findings")
    if findings is not None:
        if not isinstance(findings, list):
            problems.append("findings 不是数组")
        else:
            for index, item in enumerate(findings):
                # 每条 finding 的身份是 `ruleId`（不是 `id`）——稳定标识符
                # 用来跨版本对照，缺了说明报告结构漂移了。
                if not isinstance(item, dict) or "ruleId" not in item:
                    problems.append(f"findings[{index}] 缺 ruleId")
                    break

    coverage = data.get("coverage")
    if isinstance(coverage, dict):
        if not isinstance(coverage.get("entries"), list):
            problems.append("coverage.entries 不是数组")
        if "hasGaps" not in coverage:
            problems.append("coverage 缺 hasGaps")
    elif coverage is not None:
        problems.append("coverage 不是对象")

    limitations = data.get("limitations")
    if limitations is not None:
        if not isinstance(limitations, list):
            problems.append("limitations 不是数组")
        else:
            for index, item in enumerate(limitations):
                if not isinstance(item, dict) or "code" not in item:
                    problems.append(f"limitations[{index}] 不是 {{code, text}} 对象")
                    break

    return problems


def compute_verdict(results: list["Check"]) -> str:
    """GO / NO-GO / INCOMPLETE。

    规则只在「有没有失败」「有没有需要人却没人答的项」两点上，不做任何
    加权：验收不是评分，一条 P0 失败就足以否掉整次。
    """
    if any(item.status == STATUS_FAIL for item in results):
        return "NO-GO"
    if any(item.status == STATUS_UNVERIFIED for item in results):
        return "INCOMPLETE"
    return "GO"


def render_markdown(
    *, meta: dict[str, Any], results: list["Check"], verdict: str, out_dir: Path
) -> str:
    lines: list[str] = []
    lines.append("# AppInfoTool 实机验收报告")
    lines.append("")
    lines.append(f"- 时间：{meta.get('timestamp', '-')}")
    lines.append(f"- 平台：{meta.get('platform', '-')}")
    lines.append(f"- 版本：{meta.get('version', '-')}")
    lines.append(f"- 产物：`{meta.get('artifact', '-')}`")
    lines.append(f"- SHA-256：`{meta.get('sha256', '-')}`")
    lines.append(f"- 结论：**{verdict}**")
    lines.append("")
    lines.append("## 环境")
    lines.append("")
    for key, value in meta.get("environment", {}).items():
        lines.append(f"- {key}：{value}")
    lines.append("")
    lines.append("## 检查结果")
    lines.append("")
    lines.append("| 编号 | 检查项 | 结果 | 证据 / 说明 |")
    lines.append("| --- | --- | --- | --- |")
    for item in results:
        note = item.evidence.replace("\n", " ").replace("|", "\\|")
        if len(note) > 300:
            note = note[:297] + "…"
        lines.append(f"| {item.id} | {item.title} | {item.status} | {note} |")
    lines.append("")
    failures = [item for item in results if item.status == STATUS_FAIL]
    unverified = [item for item in results if item.status == STATUS_UNVERIFIED]
    if failures:
        lines.append("## 失败项")
        lines.append("")
        for item in failures:
            lines.append(f"### {item.id} {item.title}")
            lines.append("")
            lines.append("```")
            lines.append(item.evidence)
            lines.append("```")
            lines.append("")
    if unverified:
        lines.append("## 未完成项")
        lines.append("")
        lines.append("以下项目需要人工判断，本次没有执行——**未执行不等于通过**。")
        lines.append("")
        for item in unverified:
            lines.append(f"- {item.id} {item.title}")
        lines.append("")
    lines.append(f"证据目录：`{out_dir}`")
    lines.append("")
    return "\n".join(lines)


def render_json(meta: dict[str, Any], results: list["Check"], verdict: str) -> str:
    payload = {
        "meta": meta,
        "verdict": verdict,
        "checks": [
            {
                "id": item.id,
                "title": item.title,
                "kind": item.kind,
                "status": item.status,
                "evidence": item.evidence,
            }
            for item in results
        ],
    }
    return json.dumps(payload, ensure_ascii=False, indent=2)


# --------------------------------------------------------------------------- #
# 检查项模型
# --------------------------------------------------------------------------- #


@dataclass
class Check:
    id: str
    title: str
    kind: str  # auto / manual
    status: str = STATUS_UNVERIFIED
    evidence: str = ""


@dataclass
class RunContext:
    artifact: Path | None
    out_dir: Path
    interactive: bool
    export_json: Path | None
    thumbnail_selftest: Path | None
    expect_sha256: str | None
    version: str
    logs_collected: list[Path] = field(default_factory=list)
    cache: dict[str, Any] = field(default_factory=dict)


# --------------------------------------------------------------------------- #
# 平台环境
# --------------------------------------------------------------------------- #


def collect_environment() -> dict[str, str]:
    env: dict[str, str] = {
        "os": f"{platform.system()} {platform.release()}",
        "machine": platform.machine(),
        "python": platform.python_version(),
        "session": os.environ.get("XDG_SESSION_TYPE", "-"),
    }
    try:
        if platform.system() == "Windows":
            import winreg

            with winreg.OpenKey(
                winreg.HKEY_CURRENT_USER, r"Control Panel\Desktop"
            ) as key:
                try:
                    dpi = winreg.QueryValueEx(key, "LogPixels")[0]
                    env["dpi"] = f"{dpi} ({int(dpi) * 100 // 96}%)"
                except FileNotFoundError:
                    env["dpi"] = "未设置（通常 100%）"
        elif platform.system() == "Linux":
            if shutil.which("xrandr"):
                out = subprocess.run(
                    ["xrandr", "--current"], capture_output=True, text=True, timeout=10
                ).stdout
                match = re.search(r"connected.*?(\d+)x(\d+)\+", out)
                if match:
                    env["display"] = f"{match.group(1)}x{match.group(2)}"
            env["scale"] = os.environ.get(
                "GDK_SCALE", os.environ.get("QT_SCALE_FACTOR", "1（默认）")
            )
        elif platform.system() == "Darwin":
            out = subprocess.run(
                ["system_profiler", "SPDisplaysDataType"],
                capture_output=True,
                text=True,
                timeout=30,
            ).stdout
            resolution = re.search(r"Resolution:\s*(.+)", out)
            if resolution:
                env["display"] = resolution.group(1).strip()
    except Exception as error:  # noqa: BLE001 - 环境采集失败不该中断验收
        env["probe_error"] = str(error)
    return env


# --------------------------------------------------------------------------- #
# 自动检查
# --------------------------------------------------------------------------- #


def check_artifact_integrity(ctx: RunContext) -> Check:
    check = Check("A1", "产物完整性（存在、类型、SHA-256、大小）", "auto")
    artifact = ctx.artifact
    if artifact is None or not artifact.exists():
        check.status = STATUS_FAIL
        check.evidence = f"找不到产物：{artifact}"
        return check
    kind = detect_artifact_kind(artifact)
    ctx.cache["kind"] = kind
    if kind in ("missing", "unknown", "unknown-dir"):
        check.status = STATUS_FAIL
        check.evidence = f"无法识别产物类型：{kind}（{artifact}）"
        return check

    if artifact.is_dir():
        check.evidence = f"类型={kind}；目录={artifact}"
        check.status = STATUS_PASS
        if kind == "windows-dir":
            exe = artifact / "AppInfoTool.exe"
            ctx.cache["exe"] = exe
            check.evidence += f"；可执行文件={exe.name}（{exe.stat().st_size} B）"
        return check

    digest = sha256_file(artifact)
    ctx.cache["sha256"] = digest
    size = artifact.stat().st_size
    check.evidence = f"类型={kind}；{size / 1e6:.1f} MB；sha256={digest}"
    if ctx.expect_sha256:
        if digest.lower() != ctx.expect_sha256.lower():
            check.status = STATUS_FAIL
            check.evidence += f"\n期望 {ctx.expect_sha256.lower()}，实际 {digest}"
            return check
        check.evidence += "（与期望一致）"
    check.status = STATUS_PASS
    return check


def _launch_command(ctx: RunContext) -> list[str] | None:
    kind = ctx.cache.get("kind")
    artifact = ctx.artifact
    if artifact is None:
        return None
    if kind == "appimage":
        artifact.chmod(artifact.stat().st_mode | 0o111)
        return [str(artifact)]
    if kind == "linux-dir":
        return None
    if kind == "windows-dir":
        return [str(artifact / "AppInfoTool.exe")]
    if kind == "pe":
        return [str(artifact)]
    if kind == "elf":
        return [str(artifact)]
    if kind == "macos-app":
        executable = artifact / "Contents" / "MacOS" / "AppInfoTool"
        if executable.is_file():
            return [str(executable)]
    if kind == "macho":
        return [str(artifact)]
    return None


def _collect_logs(out_dir: Path) -> list[Path]:
    """把最近写过的日志复制进报告目录。

    应用自己的日志位置随平台不同（`~/.local/state`、`%APPDATA%`、
    `~/Library/Logs`），这里只找「最近 10 分钟内修改过」的文件，避免把
    几年前的旧日志当成这次运行的证据。
    """
    candidates: list[Path] = []
    home = Path.home()
    if platform.system() == "Windows":
        roots = [Path(os.environ.get("APPDATA", home / "AppData/Roaming"))]
    elif platform.system() == "Darwin":
        roots = [home / "Library" / "Logs", home / "Library" / "Application Support"]
    else:
        roots = [
            Path(os.environ.get("XDG_STATE_HOME", home / ".local/state")),
            Path(os.environ.get("XDG_DATA_HOME", home / ".local/share")),
        ]
    cutoff = time.time() - 600
    for root in roots:
        if not root.exists():
            continue
        for path in root.rglob("*appinfotool*"):
            try:
                if path.is_file() and path.stat().st_mtime >= cutoff:
                    candidates.append(path)
            except OSError:
                continue
    copied: list[Path] = []
    log_dir = out_dir / "logs"
    log_dir.mkdir(parents=True, exist_ok=True)
    for index, path in enumerate(candidates[:10]):
        try:
            target = log_dir / f"{index}-{path.name}"
            shutil.copy2(path, target)
            copied.append(target)
        except OSError:
            continue
    return copied


def check_launch(ctx: RunContext) -> Check:
    check = Check("A2", "启动后 15 秒内不退出", "auto")
    command = _launch_command(ctx)
    if command is None:
        check.status = STATUS_SKIP
        check.evidence = f"产物类型 {ctx.cache.get('kind')} 不支持自动启动，请手动打开"
        return check
    try:
        process = subprocess.Popen(
            command,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
        )
    except OSError as error:
        check.status = STATUS_FAIL
        check.evidence = f"启动失败：{error}"
        return check

    deadline = time.time() + MAX_LAUNCH_SECONDS
    while time.time() < deadline:
        code = process.poll()
        if code is not None:
            output = (process.stdout.read() if process.stdout else "") or ""
            check.status = STATUS_FAIL
            check.evidence = f"启动后立即退出，exit={code}\n{output[-2000:]}"
            return check
        time.sleep(0.5)

    check.status = STATUS_PASS
    check.evidence = f"进程存活 {MAX_LAUNCH_SECONDS}s（pid {process.pid}）"
    try:
        process.terminate()
        process.wait(timeout=10)
    except Exception:  # noqa: BLE001
        process.kill()
    ctx.logs_collected = _collect_logs(ctx.out_dir)
    if ctx.logs_collected:
        check.evidence += f"；已收集 {len(ctx.logs_collected)} 个日志文件"
    else:
        check.evidence += "；没有找到最近 10 分钟内的应用日志"
    return check


def check_file_association(ctx: RunContext) -> Check:
    check = Check("A3", "文件关联（.apk / .ipa）", "auto")
    system = platform.system()
    try:
        if system == "Windows":
            import winreg

            findings = []
            for extension in (".apk", ".ipa", ".aab"):
                try:
                    with winreg.OpenKey(
                        winreg.HKEY_CURRENT_USER, rf"Software\Classes\{extension}"
                    ) as key:
                        value = winreg.QueryValue(key, None)
                        findings.append(f"{extension} → {value or '空'}")
                except FileNotFoundError:
                    findings.append(f"{extension} → 未注册")
            check.status = (
                STATUS_PASS if all("未注册" not in item for item in findings) else STATUS_FAIL
            )
            check.evidence = "；".join(findings)
        elif system == "Linux":
            if not shutil.which("gio"):
                check.status = STATUS_SKIP
                check.evidence = "没有 gio，无法查询默认应用"
                return check
            out = subprocess.run(
                ["gio", "mime", "application/vnd.android.package-archive"],
                capture_output=True,
                text=True,
                timeout=10,
            ).stdout
            combined = out + subprocess.run(
                ["gio", "mime", "application/octet-stream"],
                capture_output=True,
                text=True,
                timeout=10,
            ).stdout
            hit = "appinfotool" in combined.lower()
            check.status = STATUS_PASS if hit else STATUS_FAIL
            check.evidence = out.strip()[:500] or "gio 没有返回默认应用"
        else:
            check.status = STATUS_SKIP
            check.evidence = f"{system} 不检查文件关联"
    except Exception as error:  # noqa: BLE001
        check.status = STATUS_FAIL
        check.evidence = f"查询失败：{error}"
    return check


def check_thumbnail_selftest(ctx: RunContext) -> Check:
    check = Check("A4", "缩略图处理器自检（Windows 专有）", "auto")
    if platform.system() != "Windows":
        check.status = STATUS_SKIP
        check.evidence = "仅 Windows 提供缩略图处理器"
        return check
    if ctx.thumbnail_selftest is None:
        check.status = STATUS_UNVERIFIED
        check.evidence = "未提供 --thumbnail-selftest，无法自动验证"
        return check
    try:
        completed = subprocess.run(
            [str(ctx.thumbnail_selftest)],
            capture_output=True,
            text=True,
            timeout=120,
        )
    except Exception as error:  # noqa: BLE001
        check.status = STATUS_FAIL
        check.evidence = f"运行失败：{error}"
        return check
    output = (completed.stdout or "") + (completed.stderr or "")
    check.status = STATUS_PASS if completed.returncode == 0 else STATUS_FAIL
    check.evidence = f"exit={completed.returncode}\n{output[-2000:]}"
    return check


def check_export_json_step(ctx: RunContext) -> Check:
    check = Check("A5", "导出的报告 JSON 与契约一致", "auto")
    if ctx.export_json is None:
        check.status = STATUS_UNVERIFIED
        check.evidence = "未提供 --export-json；请在应用里导出一次 JSON 后重跑"
        return check
    problems = check_export_json(ctx.export_json)
    if problems:
        check.status = STATUS_FAIL
        check.evidence = "\n".join(problems)
    else:
        check.status = STATUS_PASS
        check.evidence = f"{ctx.export_json.name} 通过版本/必需键/形状检查"
    return check


# --------------------------------------------------------------------------- #
# 人工检查项（脚本判断不了，必须问人）
# --------------------------------------------------------------------------- #

MANUAL_CHECKS: dict[str, list[tuple[str, str]]] = {
    "Windows": [
        ("M1", "窗口默认尺寸不小于 760×520，七个 Tab 都能打开且不溢出"),
        ("M2", "资源管理器里 .apk 显示应用图标（缩略图处理器已生效）"),
        ("M3", "双击 .apk / .ipa 能拉起本应用并打开该文件"),
        ("M4", "设置 → 诊断与日志：导出日志、打开目录、清理缓存都可用"),
        ("M5", "adb 设备列表显示 ABI / 可用空间 / 序列号；安装 APK 成功并实时滚动日志"),
        ("M6", "-r / -d / -t 三个勾选分别生效；安装失败原因中文化"),
        ("M7", "最近安装表记录成功与失败，重启后仍保留"),
        ("M8", "导出 Markdown / JSON / HTML 均正常，中文不乱码；导出到含空格与中文的路径不失败"),
    ],
    "Linux": [
        ("M1", "AppImage 双击或命令行均可启动，无缺库报错"),
        ("M2", "Wayland 与 X11 各启动一次（记录会话类型）；125% / 150% 缩放不溢出"),
        ("M3", "中文字体正常（无豆腐块）；深色 / 浅色主题切换正常"),
        ("M4", "未安装 aapt2 时 APK 仍能解析，界面不要求先装 aapt2"),
        ("M5", "设置 → 工具路径：未检测到 aapt2/apksigner 时提示可下载，下载后可用"),
        ("M6", "导出 Markdown / JSON / HTML 同 Windows；含中文路径不失败"),
        ("M7", "adb 可用时安装流程同 Windows；无 adb 时给出明确提示且不阻塞其它功能"),
    ],
    "Darwin": [
        ("M1", "窗口默认尺寸与七个 Tab 正常，暗色主题下文字对比度足够"),
        ("M2", "拖入 XAPK / IPA 能解析出分包与证书链，损坏包给出明确错误"),
        ("M3", "导出 Markdown / JSON / HTML 正常，schema 为 16"),
        ("M4", "iOS 真机：idevice_id -l 能看到 UDID，安装页能列出设备（名称 / 版本 / 机型）"),
        ("M5", "点安装后日志实时滚动，失败时保留 ideviceinstaller 原始错误"),
        ("M6", "IPA 文件条显示应用名 / Bundle ID / 版本（Build），与 Info.plist 一致"),
    ],
}


def ask_manual(check: Check, interactive: bool) -> Check:
    if not interactive:
        check.status = STATUS_UNVERIFIED
        check.evidence = "非交互模式，未执行人工检查"
        return check
    print(f"\n[{check.id}] {check.title}")
    print("  通过 = y，失败 = n，未执行 = 回车（或 s）")
    try:
        answer = input("  > ").strip().lower()
    except EOFError:
        answer = ""
    if answer.startswith("y"):
        check.status = STATUS_PASS
        check.evidence = "人工确认通过"
    elif answer.startswith("n"):
        check.status = STATUS_FAIL
        try:
            detail = input("  失败原因 / 截图路径：").strip()
        except EOFError:
            detail = ""
        check.evidence = detail or "人工判定失败（未填原因）"
    else:
        check.status = STATUS_UNVERIFIED
        check.evidence = "人工未执行"
    return check


# --------------------------------------------------------------------------- #
# 主流程
# --------------------------------------------------------------------------- #


def run(ctx: RunContext) -> int:
    system = platform.system()
    print(f"AppInfoTool 实机验收 · {system} · 版本 {ctx.version or '未指定'}")

    results: list[Check] = []
    for step in (
        check_artifact_integrity,
        check_launch,
        check_file_association,
        check_thumbnail_selftest,
        check_export_json_step,
    ):
        check = step(ctx)
        results.append(check)
        print(f"  {check.id} {check.title}: {check.status}")

    for check_id, title in MANUAL_CHECKS.get(system, []):
        results.append(ask_manual(Check(check_id, title, "manual"), ctx.interactive))

    verdict = compute_verdict(results)
    meta = {
        "timestamp": _dt.datetime.now().astimezone().isoformat(timespec="seconds"),
        "platform": f"{platform.system()} {platform.release()} ({platform.machine()})",
        "version": ctx.version or "-",
        "artifact": str(ctx.artifact) if ctx.artifact else "-",
        "sha256": ctx.cache.get("sha256", "-"),
        "environment": collect_environment(),
        "verdict": verdict,
    }

    ctx.out_dir.mkdir(parents=True, exist_ok=True)
    (ctx.out_dir / "report.md").write_text(
        render_markdown(meta=meta, results=results, verdict=verdict, out_dir=ctx.out_dir),
        encoding="utf-8",
    )
    (ctx.out_dir / "report.json").write_text(
        render_json(meta, results, verdict), encoding="utf-8"
    )

    print(f"\n结论：{verdict}")
    print(f"报告：{ctx.out_dir / 'report.md'}")
    print(f"证据：{ctx.out_dir / 'logs'}")
    if verdict == "GO":
        return 0
    if verdict == "NO-GO":
        return 1
    return 2


def default_out_dir() -> Path:
    stamp = _dt.datetime.now().strftime("%Y%m%d-%H%M%S")
    return Path.cwd() / f"acceptance-{platform.system().lower()}-{stamp}"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="AppInfoTool 实机验收：自动检查 + 人工确认 + 生成报告"
    )
    parser.add_argument("--artifact", help="应用产物路径（.AppImage / .exe / .app）")
    parser.add_argument("--version", default="", help="版本号，例如 3.0.0-rc.1")
    parser.add_argument("--out", default="", help="报告输出目录")
    parser.add_argument("--expect-sha256", default="", help="期望的产物 SHA-256")
    parser.add_argument("--export-json", default="", help="从应用导出的报告 JSON 路径")
    parser.add_argument(
        "--thumbnail-selftest", default="", help="Windows 缩略图自检程序路径"
    )
    parser.add_argument(
        "--non-interactive",
        action="store_true",
        help="不问人工项（全部记为未执行，结论最多 INCOMPLETE）",
    )
    args = parser.parse_args(argv)

    out_dir = Path(args.out).expanduser() if args.out else default_out_dir()
    ctx = RunContext(
        artifact=Path(args.artifact).expanduser() if args.artifact else None,
        out_dir=out_dir,
        interactive=not args.non_interactive,
        export_json=Path(args.export_json).expanduser() if args.export_json else None,
        thumbnail_selftest=(
            Path(args.thumbnail_selftest).expanduser()
            if args.thumbnail_selftest
            else None
        ),
        expect_sha256=args.expect_sha256 or None,
        version=normalize_version(args.version),
    )
    return run(ctx)


if __name__ == "__main__":
    sys.exit(main())
