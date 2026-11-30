# 开发工作流与 Skill 选择

## 阶段划分（3.1.0）

| Stage | 内容 | 门禁 |
| --- | --- | --- |
| 0 | 基线审计 | 报告落盘、Git 基线可查 |
| 1 | Skills 工具包 | `sync_skills.py --check` + `test_skills.py` |
| 2 | AI Provider | mock 测试、Key 不入日志 |
| 3 | Evidence Engine | 无完整样本外发、预算可查 |
| 4 | 单应用 AI 分析 | 负向测试（伪造 ID/证据不足） |
| 5/6 | 双包 diff | 每条差异有证据、签名变化可区分 |
| 7 | UI/报告/任务 | 设计系统一致、schema 校验 |
| 8 | CLI/国际化/回归 | 旧命令兼容、六语言键完整 |
| 9 | 发布验收 | 全量测试 + 实机证据 |

## Skill 选择表

| 请求特征 | 加载 |
| --- | --- |
| 梳理仓库、评估完成度、找重复实现 | `appinfotool-baseline-audit` |
| 证据模型、Coverage、脱敏、预算 | `appinfotool-evidence-engineering` |
| 六大风险研判、置信度、误报约束 | `appinfotool-ai-security-analysis` |
| 原包 vs 加固包、原包 vs 重签名包 | `appinfotool-package-diff` |
| OpenAI/DeepSeek/Gemini/Qwen 接入 | `appinfotool-ai-provider-integration` |
| 报告 schema、HTML/JSON/Markdown、验收 | `appinfotool-security-report` |
| 跨多层、需要拆阶段 | 本 Skill + 上述 1–2 个 |

## 门禁命令（按顺序）

```bash
flutter analyze
dart format --output=none --set-exit-if-changed lib test packages tool
flutter test
python3 -m unittest tool/skills/test_skills.py -v
python3 tool/skills/validate_skills.py
python3 tool/skills/sync_skills.py --check
```

## 汇报模板

见 `docs/audit/APPINFOTOOL_3.1.0_BASELINE_AUDIT.md` 的「§21 汇报格式」要求：执行结论 / 代码变更 / 完成情况 / 测试证据 / 质量分析 / 遗留问题 / 下一阶段准入。
