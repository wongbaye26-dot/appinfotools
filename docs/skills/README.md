# 项目内置 Skills（3.1.0）

Skills 是给 AI Agent 读的工作流说明书：教它怎么读证据、怎么下结论、怎么交付。
它们**不是**应用运行时的判定逻辑——判定仍全部在 Dart 引擎里。

## 目录与镜像

| 路径 | 角色 |
| --- | --- |
| `.agents/skills/` | **唯一事实来源**，七个 Skill 与各自的 `references/` |
| `.claude/skills/` | 由 `tool/skills/sync_skills.py` 生成的镜像（Claude Code 只扫描这里） |
| `docs/ai-security/` | 跨 Skill 的统一规范：分类 JSON、证据、置信度、隐私、运行时 Prompt 政策 |

改 Skill 的顺序：改 `.agents/skills/` → 跑 `python3 tool/skills/sync_skills.py` → 跑校验。

## 七个 Skill

| Skill | 负责 |
| --- | --- |
| `appinfotool-project-orchestrator` | 阶段划分、Skill 选择、门禁命令、汇报格式 |
| `appinfotool-baseline-audit` | 仓库基线审计与需求矩阵（只读） |
| `appinfotool-evidence-engineering` | 证据包、稳定 ID、Coverage、脱敏、预算 |
| `appinfotool-ai-security-analysis` | 六大风险族研判与置信度（不含运行时 Prompt） |
| `appinfotool-package-diff` | 原包 vs 加固包 / 原包 vs 重签名包 |
| `appinfotool-ai-provider-integration` | Provider 适配、错误处理、Key 安全 |
| `appinfotool-security-report` | AI 报告 schema 与渲染、验收清单 |

## 单一事实来源

| 事实 | 来源 |
| --- | --- |
| 分类枚举、严重度、置信度、证据来源 | `packages/analysis_model/lib/src/security_finding.dart` |
| 报告结构（静态） | `packages/analysis_model/lib/src/report_schema.dart` + `docs/contracts/analysis-report-v16.schema.json` |
| 风险族与规则前缀 | `docs/ai-security/risk-taxonomy.json`（人读版 `risk-taxonomy.md`） |
| AI 报告结构 | `.agents/skills/appinfotool-security-report/references/output-schema.json` |
| 敏感信息模型 | `packages/analysis_model/lib/src/v3/secret_match.dart`、`secret_scanner.dart` |
| 误报处置 | `lib/utils/disposition_store.dart` |

Skills 不定义新分类、不复制规则表。`tool/skills/validate_skills.py` 会比对
JSON 映射与 Dart 枚举、检查引用路径、并要求 `.claude/skills` 与源目录逐字节一致。

## 与运行时提示词的分工

当前应用内没有 AI 调用。3.1.0 的运行时 system prompt 属于产品代码
（`lib/features/ai_security/`），其边界写在 `docs/ai-security/runtime-prompt-policy.md`：

- Skills 只描述**研发流程与判定政策**；
- 运行时 Prompt 描述**模型行为**，不得复制分类表；
- 改 Prompt 必须同步改政策文档并补负向测试。

## 验收

```bash
python3 tool/skills/validate_skills.py      # S01–S04, S09, S10
python3 tool/skills/sync_skills.py --check  # 镜像与源目录一致
python3 -m unittest tool/skills/test_skills.py -v
```

三件事都在 CI 的 `Skills self-test (S01–S10)` 步骤里。

## 限制

- DSH 不会自动加载本目录（Claude Code 会）。本仓库用 `validate_skills.py` 按同一约定
  模拟「可发现性」，不能替代宿主真正的扫描。
- `references/` 里指向的业务代码路径必须真实存在；路径改名要在同一次提交里改掉引用。
