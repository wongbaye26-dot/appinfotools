#!/usr/bin/env python3
"""把 .agents/skills 同步到 .claude/skills（Claude Code 只认后者）。

唯一事实来源是 .agents/skills；本脚本只做单向复制，--check 只比较不写入。
"""

from __future__ import annotations

import argparse
import shutil
import sys
from pathlib import Path

SOURCE = Path(".agents/skills")
MIRROR = Path(".claude/skills")
IGNORED = {"__pycache__", ".DS_Store", ".gitkeep"}


def _files(root: Path) -> dict[Path, bytes]:
    if not root.is_dir():
        return {}
    return {
        path.relative_to(root): path.read_bytes()
        for path in root.rglob("*")
        if path.is_file() and not (set(path.parts) & IGNORED)
    }


def diff(source: Path = SOURCE, mirror: Path = MIRROR) -> list[str]:
    src = _files(source)
    dst = _files(mirror)
    problems = []
    for rel in sorted(set(src) - set(dst)):
        problems.append(f"缺少 {rel}")
    for rel in sorted(set(dst) - set(src)):
        problems.append(f"多余 {rel}")
    for rel in sorted(set(src) & set(dst)):
        if src[rel] != dst[rel]:
            problems.append(f"内容不同 {rel}")
    return problems


def sync(source: Path = SOURCE, mirror: Path = MIRROR) -> None:
    if not source.is_dir():
        raise SystemExit(f"源目录不存在：{source}")
    if mirror.exists():
        shutil.rmtree(mirror)
    shutil.copytree(source, mirror, ignore=shutil.ignore_patterns(*IGNORED))


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="同步项目内置 Skills 到 Claude Code 镜像")
    parser.add_argument("--check", action="store_true", help="只检查差异，不写入")
    args = parser.parse_args(argv)
    if args.check:
        problems = diff()
        for problem in problems:
            print(f"- {problem}")
        print("镜像一致" if not problems else f"镜像不一致（{len(problems)} 处）")
        return 1 if problems else 0
    sync()
    problems = diff()
    if problems:
        for problem in problems:
            print(f"- {problem}")
        return 1
    print(f"已同步：{SOURCE} → {MIRROR}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
