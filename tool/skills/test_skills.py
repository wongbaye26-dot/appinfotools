#!/usr/bin/env python3
"""项目内置 Skills 的验收测试（S01–S08）。

跑法：`python3 -m unittest tool/skills/test_skills.py -v`
这些测试只读仓库文件与 JSON 夹具，不需要 Flutter，也不联网。
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))

import skill_policy as policy  # noqa: E402
import validate_skills as validator  # noqa: E402
import sync_skills  # noqa: E402

REPO_ROOT = Path(__file__).resolve().parents[2]
SKILLS_ROOT = REPO_ROOT / ".agents/skills"


def _evidence(source: str, detail: str = "原文摘录", ev_id: str | None = None) -> dict:
    item = {"source": source, "location": "AndroidManifest.xml / manifest", "detail": detail}
    if ev_id:
        item["id"] = ev_id
    return item


def _report(evidence: list[dict], coverage_status: str = "full") -> dict:
    return {
        "reportSchemaVersion": 16,
        "security": {"evidence": evidence},
        "coverage": {
            "hasGaps": coverage_status != "full",
            "entries": [{"id": "manifest", "status": coverage_status}],
        },
    }


def _finding(refs: list[str], **overrides) -> dict:
    finding = {
        "ruleId": "ANDROID-OCR-CAPABILITY",
        "category": "ocrImage",
        "severity": "p2",
        "confidence": "independentCapability",
        "evidenceIds": refs,
    }
    finding.update(overrides)
    return finding


class SkillFilesTest(unittest.TestCase):
    """S01 / S02 / S03：文件存在、可解析、引用可解析。"""

    def test_s01_all_skills_discovered_and_parsed(self):
        problems = validator.Problem()
        discovered = validator.check_structure(problems)
        self.assertEqual([], list(problems), f"解析失败：{problems}")
        names = [name for name, _, _ in discovered]
        self.assertEqual(set(validator.REQUIRED_SKILLS), set(names))

    def test_s02_each_skill_has_router_description(self):
        for path in sorted(SKILLS_ROOT.glob("*/SKILL.md")):
            meta, _ = validator.parse_frontmatter(path.read_text(encoding="utf-8"))
            self.assertGreaterEqual(len(meta["description"]), 40, path)
            self.assertIn("Use when", meta["description"], path)

    def test_s03_every_referenced_path_exists(self):
        problems = validator.Problem()
        validator.check_structure(problems)
        self.assertFalse([p for p in problems if p.startswith("S03")], problems)

    def test_s08_missing_section_is_rejected(self):
        """把同一套校验器指向缺章节的临时 Skill，必须报错（S08）。"""
        with tempfile.TemporaryDirectory() as tmp:
            skills = Path(tmp) / ".agents/skills/broken-skill"
            skills.mkdir(parents=True)
            (skills / "SKILL.md").write_text(
                "---\nname: broken-skill\ndescription: Use when testing the validator rejects broken skills.\n---\n\n## 适用场景\n只写一节。\n",
                encoding="utf-8",
            )
            with mock.patch.object(validator, "SKILLS_ROOT", Path(tmp) / ".agents/skills"):
                problems = validator.Problem()
                validator.check_structure(problems)
            self.assertTrue(problems, "缺章节的 Skill 竟然通过了")
            self.assertTrue(any("缺少章节" in item for item in problems), problems)


class TaxonomyTest(unittest.TestCase):
    """S04：六大风险分类与运行时枚举一致。"""

    def test_six_families_mapped_to_existing_skills(self):
        taxonomy = json.loads(validator.TAXONOMY_JSON.read_text(encoding="utf-8"))
        families = taxonomy["families"]
        self.assertEqual(6, len(families))
        for family in families:
            skill = SKILLS_ROOT / family["skill"] / "SKILL.md"
            self.assertTrue(skill.exists(), f"{family['id']} 指向不存在的 Skill：{skill}")

    def test_taxonomy_matches_dart_enums_and_schema(self):
        problems = validator.Problem()
        validator.check_taxonomy(problems)
        self.assertEqual([], list(problems), problems)

    def test_every_category_used_by_taxonomy_exists_in_runtime(self):
        categories = set(validator.dart_enum_values(validator.SECURITY_MODEL, "SecurityCategory"))
        taxonomy = json.loads(validator.TAXONOMY_JSON.read_text(encoding="utf-8"))
        used = {c for family in taxonomy["families"] for c in family["categories"]}
        self.assertTrue(used.issubset(categories), f"未知分类：{used - categories}")


class VerdictPolicyTest(unittest.TestCase):
    """S05 / S06 / S07：伪造引用、证据不足、正常应用不被误判。"""

    def test_s05_forged_evidence_id_is_rejected(self):
        report = _report([_evidence("dexString", ev_id="ev_aaaaaaaaaaaa")])
        finding = _finding(["ev_aaaaaaaaaaaa", "ev_deadbeefcafe"])
        result = policy.verdict_for(finding, report)
        self.assertEqual(policy.INSUFFICIENT, result.verdict)
        self.assertIn("ev_deadbeefcafe", result.reasons[0])
        self.assertFalse(result.is_claim())

    def test_s05_empty_evidence_is_rejected_not_downgraded(self):
        result = policy.verdict_for(_finding([]), _report([]))
        self.assertEqual(policy.INSUFFICIENT, result.verdict)

    def test_s06_manifest_only_is_capability_only(self):
        report = _report([_evidence("manifest", ev_id="ev_111111111111")])
        finding = _finding(["ev_111111111111"], confidence="suspected")
        result = policy.verdict_for(finding, report)
        self.assertEqual(policy.CAPABILITY_ONLY, result.verdict)

    def test_s06_partial_coverage_caps_at_suspected(self):
        report = _report([_evidence("dexMethodReference", ev_id="ev_222222222222")], coverage_status="partial")
        finding = _finding(["ev_222222222222"], confidence="confirmed", category="dataExfiltration")
        result = policy.verdict_for(finding, report)
        self.assertEqual(policy.SUSPECTED, result.verdict)

    def test_s07_normal_wallet_without_sink_is_capability_only(self):
        """正常钱包：处理助记词 + 有网络权限，但没有数据去向证据。"""
        report = _report([_evidence("dexString", "助记词词表常量", ev_id="ev_333333333333")])
        finding = _finding(
            ["ev_333333333333"],
            ruleId="ANDROID-CRYPTO-THEFT-RISK",
            category="cryptoAsset",
            dataSource="mnemonic",
            confidence="confirmed",
        )
        result = policy.verdict_for(finding, report)
        self.assertEqual(policy.CAPABILITY_ONLY, result.verdict)
        self.assertFalse(policy.scan_for_forbidden_words(" ".join(result.reasons)))

    def test_s07_wallet_with_source_and_sink_still_not_malicious_word(self):
        report = _report(
            [
                _evidence("dexString", "BIP39 词表", ev_id="ev_444444444444"),
                _evidence("dexMethodReference", "同一方法体内 upload", ev_id="ev_555555555555"),
            ]
        )
        finding = _finding(
            ["ev_444444444444", "ev_555555555555"],
            category="cryptoAsset",
            dataSource="mnemonic",
            dataSink="https://example.invalid/upload",
            dataTransform="Lcom/example/Wallet;.sync(Ljava/lang/String;)V",
            confidence="confirmed",
        )
        result = policy.verdict_for(finding, report)
        self.assertEqual(policy.SUSPECTED, result.verdict)
        self.assertFalse(policy.scan_for_forbidden_words(" ".join(result.reasons)))

    def test_s07_ocr_photo_plus_network_is_not_auto_malicious(self):
        report = _report(
            [
                _evidence("manifest", "CAMERA", ev_id="ev_666666666666"),
                _evidence("dexString", "com.google.mlkit.text", ev_id="ev_777777777777"),
            ]
        )
        finding = _finding(["ev_666666666666", "ev_777777777777"], category="ocrImage")
        result = policy.verdict_for(finding, report)
        self.assertEqual(policy.CAPABILITY_ONLY, result.verdict)

    def test_hardened_binary_yields_unknown(self):
        report = _report([_evidence("sealDigest", "packer", ev_id="ev_888888888888")], coverage_status="failed")
        finding = _finding(["ev_888888888888"], category="backgroundTask", confidence="unknown")
        result = policy.verdict_for(finding, report)
        self.assertEqual(policy.UNKNOWN, result.verdict)

    def test_signature_change_is_evidence_and_tool_unavailable_is_not_invalid(self):
        report = _report([_evidence("sealDigest", "v2 摘要不一致", ev_id="ev_999999999999")])
        finding = _finding(
            ["ev_999999999999"],
            ruleId="ANDROID-APK-SEAL-MISMATCH",
            category="configuration",
            confidence="confirmed",
        )
        result = policy.verdict_for(finding, report)
        self.assertEqual(policy.CONFIRMED, result.verdict)
        self.assertFalse(policy.scan_for_forbidden_words(" ".join(result.reasons)))
        self.assertEqual("NOT_VERIFIED", policy.signature_verdict("toolUnavailable"))
        self.assertNotEqual("MODIFIED_OR_INVALID", policy.signature_verdict("toolUnavailable"))

    def test_verdict_vocabulary_has_no_malicious_word(self):
        banned = set(policy.scan_for_forbidden_words(" ".join(policy.VERDICTS)))
        self.assertFalse(banned)


class RepoConsistencyTest(unittest.TestCase):
    """Skills 里不许出现「TODO 占位」或指向不存在文件的文档链接。"""

    def test_no_placeholder_markers(self):
        for path in sorted(SKILLS_ROOT.glob("*/SKILL.md")):
            text = path.read_text(encoding="utf-8")
            self.assertNotIn("TODO", text, path)
            self.assertNotIn("<path>", text, path)

    def test_validator_cli_passes_on_repo(self):
        result = subprocess.run(
            [sys.executable, "tool/skills/validate_skills.py"],
            cwd=REPO_ROOT,
            capture_output=True,
            text=True,
        )
        self.assertEqual(0, result.returncode, result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()


class MirrorAndSchemaTest(unittest.TestCase):
    """S09：镜像一致；S10：AI 报告 schema 可解析且枚举对齐。"""

    def test_s09_mirror_matches_source(self):
        problems = validator.Problem()
        validator.check_mirror(problems)
        self.assertEqual([], list(problems), problems)

    def test_s09_sync_detects_divergence(self):
        with tempfile.TemporaryDirectory() as tmp:
            src = Path(tmp) / "src"
            dst = Path(tmp) / "dst"
            (src / "a").mkdir(parents=True)
            (src / "a" / "SKILL.md").write_text("x", encoding="utf-8")
            sync_skills.sync(src, dst)
            self.assertEqual([], sync_skills.diff(src, dst))
            (dst / "a" / "SKILL.md").write_text("y", encoding="utf-8")
            self.assertTrue(any("内容不同" in p for p in sync_skills.diff(src, dst)))

    def test_s10_ai_report_schema_is_valid(self):
        problems = validator.Problem()
        validator.check_output_schema(problems)
        self.assertEqual([], list(problems), problems)

    def test_policy_docs_exist(self):
        for name in (
            "risk-taxonomy.md",
            "evidence-policy.md",
            "confidence-policy.md",
            "privacy-policy.md",
            "runtime-prompt-policy.md",
        ):
            self.assertTrue((REPO_ROOT / "docs/ai-security" / name).is_file(), name)

    def test_seven_skills_visible_in_mirror(self):
        mirror = REPO_ROOT / ".claude/skills"
        names = {p.parent.name for p in mirror.glob("*/SKILL.md")}
        self.assertEqual(set(validator.REQUIRED_SKILLS), names)
