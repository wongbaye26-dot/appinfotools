#!/usr/bin/env python3
"""run_acceptance.py 的单元测试。

验收脚本本身会写「通过 / 失败」的结论，如果它自己的判定逻辑错了，就会
把不通过的构建标成 GO——这比没有脚本更糟。所以这里只测三件事：
哈希、产物类型识别、报告 JSON 检查、结论规则。UI / 启动部分靠目标机器
真实运行验证，不在单测里模拟（模拟出来的「启动成功」证明不了任何事）。

运行：python3 -m unittest tool/acceptance/test_run_acceptance.py
"""

from __future__ import annotations

import importlib.util
import json
import sys
import tempfile
import unittest
from pathlib import Path

MODULE_PATH = Path(__file__).with_name("run_acceptance.py")


def _load_module():
    spec = importlib.util.spec_from_file_location("run_acceptance", MODULE_PATH)
    module = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    # dataclass 会用 `sys.modules[cls.__module__]` 解析字符串注解；
    # 不先登记就会拿到 None 并抛 AttributeError。
    sys.modules["run_acceptance"] = module
    spec.loader.exec_module(module)
    return module


ra = _load_module()


class Sha256Tests(unittest.TestCase):
    def test_known_digest(self):
        with tempfile.NamedTemporaryFile(delete=False) as handle:
            handle.write(b"abc")
            name = handle.name
        try:
            self.assertEqual(
                ra.sha256_file(Path(name)),
                "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
            )
        finally:
            Path(name).unlink()

    def test_empty_file(self):
        with tempfile.NamedTemporaryFile(delete=False) as handle:
            name = handle.name
        try:
            self.assertEqual(
                ra.sha256_file(Path(name)),
                "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
            )
        finally:
            Path(name).unlink()


class ArtifactKindTests(unittest.TestCase):
    def _write(self, data: bytes, suffix: str = "") -> Path:
        temp = tempfile.NamedTemporaryFile(delete=False, suffix=suffix)
        temp.write(data)
        temp.close()
        self.addCleanup(lambda: Path(temp.name).unlink(missing_ok=True))
        return Path(temp.name)

    def test_elf(self):
        self.assertEqual(ra.detect_artifact_kind(self._write(b"\x7fELF" + b"\x00" * 64)), "elf")

    def test_pe(self):
        self.assertEqual(ra.detect_artifact_kind(self._write(b"MZ" + b"\x00" * 64)), "pe")

    def test_macho(self):
        self.assertEqual(
            ra.detect_artifact_kind(self._write(b"\xcf\xfa\xed\xfe" + b"\x00" * 16)), "macho"
        )

    def test_missing(self):
        self.assertEqual(ra.detect_artifact_kind(Path("/nonexistent/x")), "missing")


class ExportJsonTests(unittest.TestCase):
    def _write(self, payload) -> Path:
        temp = tempfile.NamedTemporaryFile("w", delete=False, suffix=".json")
        json.dump(payload, temp)
        temp.close()
        self.addCleanup(lambda: Path(temp.name).unlink(missing_ok=True))
        return Path(temp.name)

    def _valid(self):
        return {
            "reportSchemaVersion": ra.EXPECTED_REPORT_SCHEMA,
            "inputArtifact": {"fileName": "a.apk"},
            "application": {"appName": "A"},
            "coverage": {"hasGaps": False, "entries": []},
            "findings": [{"ruleId": "ANDROID-PERMISSION-INTERNET"}],
            "security": None,
            "limitations": [{"code": "report.hash_not_computed", "text": "x"}],
        }

    def test_valid(self):
        self.assertEqual(ra.check_export_json(self._write(self._valid())), [])

    def test_wrong_schema(self):
        payload = self._valid()
        payload["reportSchemaVersion"] = 15
        problems = ra.check_export_json(self._write(payload))
        self.assertTrue(any("reportSchemaVersion" in item for item in problems))

    def test_missing_required_key(self):
        payload = self._valid()
        del payload["coverage"]
        problems = ra.check_export_json(self._write(payload))
        self.assertTrue(any("coverage" in item for item in problems))

    def test_findings_must_be_list(self):
        payload = self._valid()
        payload["findings"] = {"items": []}
        problems = ra.check_export_json(self._write(payload))
        self.assertTrue(any("findings" in item for item in problems))

    def test_limitations_must_be_objects(self):
        payload = self._valid()
        payload["limitations"] = ["老式字符串"]
        problems = ra.check_export_json(self._write(payload))
        self.assertTrue(any("limitations" in item for item in problems))

    def test_broken_json(self):
        path = Path(tempfile.mkstemp(suffix=".json")[1])
        path.write_text("{not json", encoding="utf-8")
        self.addCleanup(lambda: path.unlink(missing_ok=True))
        problems = ra.check_export_json(path)
        self.assertTrue(problems and "不是合法 JSON" in problems[0])


class VerdictTests(unittest.TestCase):
    def _check(self, status: str):
        return ra.Check("X", "t", "auto", status=status)

    def test_all_pass_is_go(self):
        self.assertEqual(
            ra.compute_verdict([self._check(ra.STATUS_PASS), self._check(ra.STATUS_SKIP)]),
            "GO",
        )

    def test_failure_wins(self):
        self.assertEqual(
            ra.compute_verdict(
                [self._check(ra.STATUS_PASS), self._check(ra.STATUS_FAIL)]
            ),
            "NO-GO",
        )

    def test_unverified_is_incomplete_not_go(self):
        self.assertEqual(
            ra.compute_verdict(
                [self._check(ra.STATUS_PASS), self._check(ra.STATUS_UNVERIFIED)]
            ),
            "INCOMPLETE",
        )


class RenderTests(unittest.TestCase):
    def test_markdown_contains_verdict_and_rows(self):
        results = [ra.Check("A1", "产物完整性", "auto", ra.STATUS_PASS, "sha256=abc")]
        meta = {
            "timestamp": "2026-11-29T00:00:00+07:00",
            "platform": "Linux",
            "version": "3.0.0-rc.1",
            "artifact": "/tmp/x",
            "sha256": "abc",
            "environment": {"os": "Linux"},
        }
        text = ra.render_markdown(
            meta=meta, results=results, verdict="GO", out_dir=Path("/tmp/out")
        )
        self.assertIn("**GO**", text)
        self.assertIn("产物完整性", text)
        self.assertIn("sha256=abc", text)

    def test_json_round_trip(self):
        results = [ra.Check("M1", "人工项", "manual", ra.STATUS_UNVERIFIED, "未执行")]
        payload = json.loads(ra.render_json({"version": "x"}, results, "INCOMPLETE"))
        self.assertEqual(payload["verdict"], "INCOMPLETE")
        self.assertEqual(payload["checks"][0]["status"], "UNVERIFIED")


if __name__ == "__main__":
    unittest.main(argv=[sys.argv[0]])
