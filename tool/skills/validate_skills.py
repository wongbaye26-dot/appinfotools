#!/usr/bin/env python3
"""校验项目内置 Skills 的结构、引用与一致性（S01–S08 的前置）。

唯一源目录是 .agents/skills；.claude/skills 是同步出来的镜像（Claude Code 只认后者）。
只依赖标准库，CI 与本地都能直接跑。
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

SKILLS_ROOT = Path(".agents/skills")
MIRROR_ROOT = Path(".claude/skills")
TAXONOMY_JSON = Path("docs/ai-security/risk-taxonomy.json")
TAXONOMY_MD = Path("docs/ai-security/risk-taxonomy.md")
SECURITY_MODEL = Path("packages/analysis_model/lib/src/security_finding.dart")
REPORT_SCHEMA = Path("packages/analysis_model/lib/src/report_schema.dart")
OUTPUT_SCHEMA = SKILLS_ROOT / "appinfotool-security-report/references/output-schema.json"

REQUIRED_SKILLS = (
    "appinfotool-project-orchestrator",
    "appinfotool-baseline-audit",
    "appinfotool-evidence-engineering",
    "appinfotool-ai-security-analysis",
    "appinfotool-package-diff",
    "appinfotool-ai-provider-integration",
    "appinfotool-security-report",
)

REQUIRED_SECTIONS = (
    "触发条件",
    "不适用场景",
    "前置检查",
    "执行工作流",
    "输入要求",
    "输出要求",
    "禁止行为",
    "失败处理",
    "测试和验收",
    "References",
)

ALLOWED_FRONTMATTER = {"name", "description"}
REPO_PATH_PREFIXES = (
    "lib/", "packages/", "docs/", "tool/", "test/", "assets/",
    ".agents/", ".claude/", ".github/", "windows/", "macos/", "linux/",
)


class Problem(list):
    def add(self, where: str, message: str) -> None:
        self.append(f"{where}: {message}")


def parse_frontmatter(text: str) -> tuple[dict[str, str], str]:
    if not text.startswith("---"):
        raise ValueError("缺少 frontmatter（文件必须以 --- 开头）")
    end = text.find("\n---", 3)
    if end == -1:
        raise ValueError("frontmatter 未闭合")
    raw = text[3:end].strip()
    body = text[end + 4:]
    meta: dict[str, str] = {}
    key = None
    for line in raw.splitlines():
        if not line.strip():
            continue
        if line.startswith((" ", "\t")) and key:
            meta[key] += " " + line.strip()
            continue
        if ":" not in line:
            raise ValueError(f"frontmatter 行缺少冒号：{line!r}")
        key, value = line.split(":", 1)
        key = key.strip()
        meta[key] = value.strip().lstrip(">").strip()
    return meta, body


def skill_dirs(root: Path) -> list[Path]:
    return sorted(p for p in root.iterdir() if p.is_dir() and (p / "SKILL.md").is_file())


def markdown_links(body: str) -> list[str]:
    return re.findall(r"\[[^\]]*\]\(([^)]+)\)", body)


def backticked_paths(body: str) -> list[str]:
    out = []
    for token in re.findall(r"`([^`]+)`", body):
        token = token.strip()
        if token.startswith(REPO_PATH_PREFIXES) or token.startswith("./"):
            out.append(token.split()[0].rstrip("，,。.;；"))
    return out


def check_structure(problems: Problem) -> list[tuple[str, Path, str]]:
    if not SKILLS_ROOT.is_dir():
        problems.add("S01", f"{SKILLS_ROOT} 不存在")
        return []
    found = []
    seen: dict[str, Path] = {}
    for directory in skill_dirs(SKILLS_ROOT):
        rel = directory.relative_to(SKILLS_ROOT)
        text = (directory / "SKILL.md").read_text(encoding="utf-8")
        try:
            meta, body = parse_frontmatter(text)
        except ValueError as error:
            problems.add("S01", f"{rel}/SKILL.md 解析失败：{error}")
            continue
        name = meta.get("name", "")
        desc = meta.get("description", "")
        if not name or not desc:
            problems.add("S01", f"{rel} 缺少 name 或 description")
        if name != directory.name:
            problems.add("S01", f"{rel} 的 name={name!r} 与目录名不一致")
        if name in seen:
            problems.add("S01", f"{rel} 的 name 与 {seen[name]} 重复")
        seen[name] = rel
        extra = set(meta) - ALLOWED_FRONTMATTER
        if extra:
            problems.add("S01", f"{rel} 有自造 frontmatter 键：{sorted(extra)}")
        if len(desc) < 40 or "Use when" not in desc:
            problems.add("S02", f"{rel} 的 description 太短或缺少 'Use when'（路由会失败）")
        if len(desc) > 1024:
            problems.add("S02", f"{rel} 的 description 超过 1024 字符")
        missing = [s for s in REQUIRED_SECTIONS if f"## {s}" not in body]
        if missing:
            problems.add("S01", f"{rel} 缺少章节：{missing}")
        for link in markdown_links(body):
            if link.startswith(("http://", "https://", "#")):
                continue
            target = (directory / link).resolve()
            if not target.exists():
                problems.add("S03", f"{rel} 的引用不存在：{link}")
        for path in backticked_paths(body):
            if any(ch in path for ch in "<>*{"):
                continue
            if not Path(path).exists():
                problems.add("S03", f"{rel} 的引用不存在：{path}")
        found.append((name, directory, body))
    missing_required = [n for n in REQUIRED_SKILLS if n not in seen]
    if missing_required:
        problems.add("S01", f"缺少必需 Skill：{missing_required}")
    return found


def check_mirror(problems: Problem) -> None:
    if not MIRROR_ROOT.is_dir():
        problems.add("S09", f"{MIRROR_ROOT} 不存在（跑 tool/skills/sync_skills.py）")
        return
    src = {p.relative_to(SKILLS_ROOT): p for p in SKILLS_ROOT.rglob("*") if p.is_file()}
    dst = {p.relative_to(MIRROR_ROOT): p for p in MIRROR_ROOT.rglob("*") if p.is_file()}
    if set(src) != set(dst):
        only_src = sorted(str(p) for p in set(src) - set(dst))
        only_dst = sorted(str(p) for p in set(dst) - set(src))
        problems.add("S09", f"镜像文件集合不一致：缺 {only_dst}，多 {only_src}")
        return
    for rel, path in src.items():
        if path.read_bytes() != dst[rel].read_bytes():
            problems.add("S09", f"镜像内容不一致：{rel}")


def dart_enum_values(source: Path, enum_name: str) -> list[str]:
    text = source.read_text(encoding="utf-8")
    match = re.search(rf"enum\s+{enum_name}\s*\{{(.*?)\n\}}", text, re.S)
    if not match:
        return []
    return re.findall(r"^\s*([a-zA-Z][a-zA-Z0-9]*)\s*[,;]", match.group(1), re.M)


def _rules_corpus() -> str:
    chunks = []
    for pattern in ("lib/**/*.dart", "packages/**/*.dart"):
        for path in Path(".").glob(pattern):
            if "/build/" in str(path):
                continue
            try:
                chunks.append(path.read_text(encoding="utf-8", errors="ignore"))
            except OSError:
                continue
    return "\n".join(chunks)


def check_taxonomy(problems: Problem) -> None:
    if not TAXONOMY_JSON.is_file():
        problems.add("S04", f"{TAXONOMY_JSON} 不存在")
        return
    if not TAXONOMY_MD.is_file():
        problems.add("S04", f"{TAXONOMY_MD} 不存在（分类必须有人读版本）")
    taxonomy = json.loads(TAXONOMY_JSON.read_text(encoding="utf-8"))
    families = taxonomy.get("families", [])
    if len(families) != 6:
        problems.add("S04", f"风险族应为 6 个，实际 {len(families)}")
    categories = set(dart_enum_values(SECURITY_MODEL, "SecurityCategory"))
    secret_kinds = set(dart_enum_values(
        Path("packages/analysis_model/lib/src/v3/secret_match.dart"), "SecretKind"))
    corpus = _rules_corpus()
    for family in families:
        for category in family.get("categories", []):
            if category not in categories:
                problems.add("S04", f"族 {family.get('id')} 的 category={category} 不在 SecurityCategory 中")
        for kind in family.get("secretKinds", []):
            if kind not in secret_kinds:
                problems.add("S04", f"族 {family.get('id')} 的 secretKind={kind} 不在 SecretKind 中")
        prefixes = family.get("rulePrefixes", [])
        if not prefixes and not family.get("secretKinds"):
            problems.add("S04", f"族 {family.get('id')} 既没有 rulePrefixes 也没有 secretKinds")
        for prefix in prefixes:
            if prefix not in corpus:
                problems.add("S04", f"规则前缀在代码里找不到：{prefix}")
    schema_text = REPORT_SCHEMA.read_text(encoding="utf-8")
    match = re.search(r"static const int version = (\d+)", schema_text)
    if not match:
        problems.add("S04", "读不到 ReportSchema.version")
    else:
        declared = taxonomy.get("reportSchemaVersion")
        if declared != int(match.group(1)):
            problems.add("S04", f"taxonomy 的 reportSchemaVersion={declared} 与代码 {match.group(1)} 不一致")
        contract = Path(f"docs/contracts/analysis-report-v{match.group(1)}.schema.json")
        if not contract.is_file():
            problems.add("S04", f"契约文件不存在：{contract}")


def check_output_schema(problems: Problem) -> None:
    if not OUTPUT_SCHEMA.is_file():
        problems.add("S10", f"{OUTPUT_SCHEMA} 不存在")
        return
    try:
        schema = json.loads(OUTPUT_SCHEMA.read_text(encoding="utf-8"))
    except json.JSONDecodeError as error:
        problems.add("S10", f"AI 报告 schema 不是合法 JSON：{error}")
        return
    if schema.get("properties", {}).get("schemaVersion", {}).get("const") != "ai-report-1":
        problems.add("S10", "AI 报告 schema 的 schemaVersion 必须是 'ai-report-1'")
    families = schema.get("properties", {}).get("families", {}).get("items", {})
    ids = families.get("properties", {}).get("id", {}).get("enum", [])
    if len(ids) != 6:
        problems.add("S10", f"AI 报告 schema 的风险族枚举应为 6 个，实际 {len(ids)}")


def acceptance_report(problems: Problem) -> dict[str, str]:
    def status(key: str) -> str:
        return "FAIL" if any(p.startswith(f"{key}:") for p in problems) else "PASS"
    return {k: status(k) for k in ("S01", "S02", "S03", "S04", "S09", "S10")}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="校验项目内置 Skills")
    parser.add_argument("--json", action="store_true", help="输出机器可读结果")
    args = parser.parse_args(argv)
    problems = Problem()
    check_structure(problems)
    check_mirror(problems)
    check_taxonomy(problems)
    check_output_schema(problems)
    report = acceptance_report(problems)
    if args.json:
        print(json.dumps({"problems": list(problems), "checks": report}, ensure_ascii=False, indent=2))
    else:
        for key, value in report.items():
            print(f"{key}: {value}")
        for problem in problems:
            print(f"- {problem}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
