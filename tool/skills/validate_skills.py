#!/usr/bin/env python3
"""校验项目内置 Skills 的完整性（S01–S04、S08 的前置）。

只依赖标准库：CI 与本地都能直接跑，不引入 YAML 解析器。
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

SKILLS_ROOT = Path(".claude/skills")
TAXONOMY = SKILLS_ROOT / "_shared/risk-taxonomy.json"
SECURITY_MODEL = Path("packages/analysis_model/lib/src/security_finding.dart")
REPORT_SCHEMA = Path("packages/analysis_model/lib/src/report_schema.dart")

REQUIRED_SECTIONS = (
    "适用场景",
    "执行流程",
    "输入要求",
    "输出要求",
    "禁止行为",
    "失败处理",
    "证据不足处理",
    "禁止推断",
    "验收条件",
)

# frontmatter 里只允许这两个键：多余键说明作者在自造元数据。
ALLOWED_FRONTMATTER = {"name", "description"}

REPO_PATH_PREFIXES = (
    "lib/",
    "packages/",
    "docs/",
    "tool/",
    "test/",
    "assets/",
    ".claude/",
    "windows/",
    "macos/",
    "linux/",
    "android/",
    "ios/",
    ".github/",
)


class Problem(list):
    def add(self, where: str, message: str) -> None:
        self.append(f"{where}: {message}")


def parse_frontmatter(text: str) -> tuple[dict[str, str], str]:
    if not text.startswith("---"):
        raise ValueError("缺少 frontmatter（文件必须以 --- 开头）")
    end = text.find("\n---", 3)
    if end < 0:
        raise ValueError("frontmatter 没有结束标记 ---")
    raw = text[3:end].strip("\n")
    body = text[end + 4 :]
    data: dict[str, str] = {}
    for line in raw.splitlines():
        if not line.strip():
            continue
        if ":" not in line:
            raise ValueError(f"frontmatter 行不是 key: value 形式：{line!r}")
        key, value = line.split(":", 1)
        data[key.strip()] = value.strip().strip('"').strip("'")
    return data, body


def skill_files() -> list[Path]:
    return sorted(SKILLS_ROOT.glob("*/SKILL.md"))


def referenced_paths(body: str, skill_dir: Path) -> list[tuple[str, Path]]:
    """抽取正文里引用的文件路径：反引号里的仓库路径 + 相对 markdown 链接。"""
    found: list[tuple[str, Path]] = []

    for token in re.findall(r"`([^`\n]+)`", body):
        candidate = token.strip()
        if candidate.startswith(REPO_PATH_PREFIXES):
            found.append((candidate, Path(candidate)))

    for target in re.findall(r"\]\(([^)\s]+)\)", body):
        if target.startswith(("http://", "https://", "#")):
            continue
        target = target.split("#", 1)[0]
        found.append((target, (skill_dir / target).resolve()))
    return found


def check_skills(problems: Problem) -> list[dict[str, str]]:
    files = skill_files()
    if not files:
        problems.add("S01", f"{SKILLS_ROOT} 下没有 */SKILL.md")
        return []

    discovered: list[dict[str, str]] = []
    seen: dict[str, Path] = {}
    for path in files:
        rel = path.relative_to(SKILLS_ROOT)
        text = path.read_text(encoding="utf-8")
        try:
            meta, body = parse_frontmatter(text)
        except ValueError as error:
            problems.add("S01", f"{rel} 解析失败：{error}")
            continue

        name = meta.get("name", "")
        description = meta.get("description", "")
        if not name or not description:
            problems.add("S01", f"{rel} 缺少 name 或 description")
        if name and name != path.parent.name:
            problems.add("S01", f"{rel} 的 name={name!r} 与目录名不一致")
        if name in seen:
            problems.add("S01", f"{rel} 的 name 与 {seen[name]} 重复")
        seen[name] = path
        if len(description) < 40:
            problems.add("S02", f"{rel} 的 description 太短，路由会失败")
        if len(description) > 1024:
            problems.add("S02", f"{rel} 的 description 超过 1024 字符")
        extra = set(meta) - ALLOWED_FRONTMATTER
        if extra:
            problems.add("S01", f"{rel} 有自造 frontmatter 键：{sorted(extra)}")

        headings = {
            match.group(2).strip()
            for match in re.finditer(r"^(#{2,3})\s+(.+)$", body, re.MULTILINE)
        }
        missing = [section for section in REQUIRED_SECTIONS if section not in headings]
        if missing:
            problems.add("S01", f"{rel} 缺少章节：{missing}")

        for label, resolved in referenced_paths(body, path.parent):
            exists = resolved.exists() if resolved.is_absolute() else Path(resolved).exists()
            if not exists:
                problems.add("S03", f"{rel} 引用了不存在的路径：{label}")

        discovered.append({"name": name, "path": str(path), "description": description})

    return discovered


def dart_enum_values(source: Path, enum_name: str) -> list[str]:
    text = source.read_text(encoding="utf-8")
    match = re.search(
        r"enum\s+" + enum_name + r"\s*\{(?P<body>.*?)\n\}", text, re.DOTALL
    )
    if not match:
        raise ValueError(f"{source} 里找不到 enum {enum_name}")
    body = match.group("body")
    # 去掉注释与字符串，避免把文档里的词当成取值。
    body = re.sub(r"//[^\n]*", "", body)
    body = re.sub(r"///[^\n]*", "", body)
    body = re.sub(r"'[^']*'", "", body)
    values = []
    for line in body.splitlines():
        line = line.strip().rstrip(",")
        if not line or line.startswith(";"):
            continue
        token = re.match(r"([A-Za-z_][A-Za-z0-9_]*)", line)
        if token:
            values.append(token.group(1))
    return values


def check_taxonomy(problems: Problem) -> None:
    if not TAXONOMY.exists():
        problems.add("S04", f"{TAXONOMY} 不存在")
        return
    taxonomy = json.loads(TAXONOMY.read_text(encoding="utf-8"))
    families = taxonomy.get("families") or []
    if len(families) != 6:
        problems.add("S04", f"风险族应为 6 个，实际 {len(families)}")

    categories = set(dart_enum_values(SECURITY_MODEL, "SecurityCategory"))
    for family in families:
        for category in family.get("categories") or []:
            if category not in categories:
                problems.add(
                    "S04", f"族 {family['id']} 的 category={category} 不在 SecurityCategory 中"
                )

    model_text = SECURITY_MODEL.read_text(encoding="utf-8")
    rules_text = _rules_corpus()
    for family in families:
        prefixes = family.get("rulePrefixes") or []
        if family["id"] == "secrets_exposure":
            secret_kinds = set(dart_enum_values(SECURITY_MODEL.parent / "v3/secret_match.dart", "SecretKind"))
            for kind in family.get("secretKinds") or []:
                if kind not in secret_kinds:
                    problems.add("S04", f"SecretKind 里没有 {kind}")
            continue
        if not prefixes:
            problems.add("S04", f"族 {family['id']} 没有 rulePrefixes")
            continue
        for prefix in prefixes:
            if prefix not in rules_text:
                problems.add("S04", f"规则前缀在代码里找不到：{prefix}")

    schema_source = REPORT_SCHEMA.read_text(encoding="utf-8")
    version_match = re.search(r"static const int version = (\d+);", schema_source)
    if not version_match:
        problems.add("S04", "读不到 ReportSchema.version")
        return
    if int(version_match.group(1)) != int(taxonomy.get("reportSchemaVersion", -1)):
        problems.add(
            "S04",
            f"taxonomy.reportSchemaVersion={taxonomy.get('reportSchemaVersion')} "
            f"与 ReportSchema.version={version_match.group(1)} 不一致",
        )
    contract = Path(f"docs/contracts/analysis-report-v{taxonomy.get('reportSchemaVersion')}.schema.json")
    if not contract.exists():
        problems.add("S04", f"契约文件不存在：{contract}")


def _rules_corpus() -> str:
    """把两个解析包里所有 Dart 源码拼起来，做规则前缀存在性检查。

    不依赖 ripgrep：CI 的 runner 与本地环境未必装了 rg，标准库就够了。
    规则 id 只出现在这两个包里，拼接后做子串匹配与 `rg -F` 等价。
    """
    chunks: list[str] = []
    for root in (Path("lib"), Path("packages")):
        for path in root.rglob("*.dart"):
            text = str(path)
            if "/build/" in text or "/.dart_tool/" in text or text.startswith("lib/gen/"):
                continue
            chunks.append(path.read_text(encoding="utf-8", errors="ignore"))
    return "\n".join(chunks)


def acceptance_report(problems: Problem) -> dict[str, str]:
    def status(key: str) -> str:
        return "FAIL" if any(item.startswith(key) for item in problems) else "PASS"

    return {
        "S01": status("S01"),
        "S02": status("S02"),
        "S03": status("S03"),
        "S04": status("S04"),
        "S08": "PASS" if not problems else "FAIL",
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="校验项目内置 Skills")
    parser.add_argument("--json", action="store_true", help="以 JSON 输出验收矩阵")
    args = parser.parse_args(argv)

    problems = Problem()
    discovered = check_skills(problems)
    check_taxonomy(problems)
    result = acceptance_report(problems)

    if args.json:
        print(json.dumps({"skills": discovered, "result": result, "problems": problems}, ensure_ascii=False, indent=2))
    else:
        print(f"发现 {len(discovered)} 个 Skill：")
        for item in discovered:
            print(f"  - {item['name']}")
        for key, value in result.items():
            print(f"{key}: {value}")
        for problem in problems:
            print(f"  ! {problem}")

    return 0 if not problems else 1


if __name__ == "__main__":
    sys.exit(main())
