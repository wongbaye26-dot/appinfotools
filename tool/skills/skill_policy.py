"""Skill 结论策略：把「证据驱动」写成可执行规则。

这个模块**不是**分析引擎，也不读 APK：它只回答一个问题——
「给定报告里的 findings 与证据池，这条结论允许说到哪一档」。

Skill 文档（`.claude/skills/_shared/verdict-policy.md`）与测试共用这套词表，
避免「文档说降级、测试没验证」的两张皮。
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Iterable, Mapping

# 允许的结论词。故意不带 MALICIOUS：静态分析给不出定性指控。
CONFIRMED = "CONFIRMED"
SUSPECTED = "SUSPECTED"
CAPABILITY_ONLY = "CAPABILITY_ONLY"
INSUFFICIENT = "INSUFFICIENT"
UNKNOWN = "UNKNOWN"
NOT_OBSERVED = "NOT_OBSERVED"
VERDICTS = (CONFIRMED, SUSPECTED, CAPABILITY_ONLY, INSUFFICIENT, UNKNOWN, NOT_OBSERVED)

# 证据强度（越大越强）。
_STRENGTH = {
    "sealDigest": 5,
    "officialBaseline": 5,
    "dexMethodReference": 4,
    "nativeSymbol": 3,
    "machoSymbol": 3,
    "dexString": 2,
    "nativeString": 2,
    "manifest": 1,
    "infoPlist": 1,
    "privacyInfo": 1,
    "provisioning": 1,
    "networkSecurityConfig": 1,
    "zipEntry": 1,
    "artifactEntry": 1,
    "loadGraph": 3,
    "other": 0,
    "runtime": 0,
    "iocDatabase": 0,
}

# 覆盖状态里代表「根本没看」的集合。
_BLIND_STATUS = {"failed", "notScanned", "notCovered", "unknown"}


@dataclass
class Verdict:
    verdict: str
    reasons: list[str]

    def is_claim(self) -> bool:
        return self.verdict in (CONFIRMED, SUSPECTED)


def evidence_pool(report: Mapping[str, Any]) -> dict[str, Mapping[str, Any]]:
    """从报告里建证据索引。只收带 id 的条目。"""
    security = report.get("security") or {}
    pool: dict[str, Mapping[str, Any]] = {}
    for item in security.get("evidence") or []:
        if isinstance(item, Mapping) and item.get("id"):
            pool[str(item["id"])] = item
    return pool


def resolve_references(finding: Mapping[str, Any], pool: Mapping[str, Any]) -> list[str]:
    """返回引用不到的证据 ID；空列表表示全部可解析。"""
    refs: Iterable[Any] = finding.get("evidenceIds") or []
    return [str(ref) for ref in refs if str(ref) not in pool]


def _sources(finding: Mapping[str, Any], pool: Mapping[str, Any]) -> list[str]:
    """证据来源：优先用 finding 内联 evidence，否则按引用回查证据池。"""
    inline = finding.get("evidence") or []
    if inline:
        return [str(item.get("source")) for item in inline if isinstance(item, Mapping)]
    return [
        str(pool[ref].get("source"))
        for ref in finding.get("evidenceIds") or []
        if ref in pool
    ]


def _coverage_status(report: Mapping[str, Any]) -> list[str]:
    coverage = report.get("coverage") or {}
    return [str(entry.get("status")) for entry in coverage.get("entries") or []]


def cap_by_coverage(finding: Mapping[str, Any], report: Mapping[str, Any]) -> str | None:
    """覆盖有洞时给置信度上限；返回 None 表示覆盖不限制。"""
    statuses = _coverage_status(report)
    if any(status in _BLIND_STATUS for status in statuses):
        return UNKNOWN
    if any(status == "partial" for status in statuses):
        return SUSPECTED
    return None


def verdict_for(finding: Mapping[str, Any], report: Mapping[str, Any]) -> Verdict:
    """按证据强度、引用可解析性、覆盖状态推出允许的结论。"""
    pool = evidence_pool(report)
    reasons: list[str] = []

    refs = [str(ref) for ref in finding.get("evidenceIds") or []]
    if not refs and not (finding.get("evidence") or []):
        return Verdict(INSUFFICIENT, ["没有任何证据引用"])

    missing = resolve_references(finding, pool)
    if missing:
        # 伪造/失效引用：直接作废，不降级成「疑似」继续写。
        return Verdict(INSUFFICIENT, [f"引用了不存在的证据：{', '.join(missing)}"])

    sources = _sources(finding, pool)
    strength = max((_STRENGTH.get(source, 0) for source in sources), default=0)

    # 加固/加密导致的覆盖缺口优先：这时任何强结论都不可信。
    coverage_cap = cap_by_coverage(finding, report)
    if coverage_cap == UNKNOWN:
        reasons.append("覆盖维度存在 failed/notScanned 缺口")
        return Verdict(UNKNOWN, reasons)

    category = str(finding.get("category") or "")
    confidence = str(finding.get("confidence") or "")

    # 只有声明/字符串/符号：能力级上限。
    if strength <= 2:
        reasons.append("证据只到声明/字符串级别，不能证明实际行为")
        return Verdict(CAPABILITY_ONLY, reasons)

    # 钱包盗取：需要源、跳、汇三段都存在。
    if category == "cryptoAsset":
        if not finding.get("dataSink") or not finding.get("dataTransform"):
            reasons.append("缺少数据去向或中间跳，收益链不成立")
            return Verdict(CAPABILITY_ONLY, reasons)
        reasons.append("源、跳、汇三段证据齐全")
        return Verdict(SUSPECTED, reasons)

    if strength <= 3:
        reasons.append("符号/加载图级证据，未见同一路径上的传输点")
        return Verdict(SUSPECTED, reasons)

    if coverage_cap == SUSPECTED:
        reasons.append("覆盖为 partial，降级为疑似")
        return Verdict(SUSPECTED, reasons)

    if confidence == "independentCapability":
        reasons.append("报告自述仅独立能力")
        return Verdict(CAPABILITY_ONLY, reasons)

    reasons.append("存在指令级或字节级证据")
    return Verdict(CONFIRMED, reasons)


def scan_for_forbidden_words(text: str) -> list[str]:
    """Skill 输出里不允许出现的定性指控词。"""
    banned = ("malicious", "virus", "trojan", "stealer", "backdoor", "木马", "病毒", "窃取")
    lowered = text.lower()
    return [word for word in banned if word.lower() in lowered]


# 签名状态 -> 允许的说法。toolUnavailable 绝不能变成「签名无效」。
_SIGNATURE_CLAIMS = {
    "verified": "VERIFIED",
    "verificationFailed": "MODIFIED_OR_INVALID",
    "toolUnavailable": "NOT_VERIFIED",
    "unknown": "INSUFFICIENT",
}


def signature_verdict(status: str | None) -> str:
    """把签名状态翻译成可写进结论的词。未知状态按证据不足处理。"""
    return _SIGNATURE_CLAIMS.get(str(status or ""), INSUFFICIENT)
