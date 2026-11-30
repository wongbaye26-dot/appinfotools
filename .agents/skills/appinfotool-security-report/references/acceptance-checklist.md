# 报告验收清单

- [ ] schema 校验通过（`ai-report-1`）。
- [ ] 六个族都有 status/severity/confidence/rationale。
- [ ] 每条结论的 evidenceIds 非空且存在。
- [ ] 没有明文密钥（扫描 `sk-`、`ghp_`、`BEGIN PRIVATE KEY`）。
- [ ] 覆盖度列出全部 failed/notScanned 维度。
- [ ] 顶部有 AI 生成声明。
- [ ] Markdown/HTML 与 JSON 的结论一致。
- [ ] INSUFFICIENT 未被渲染成「无风险」。
