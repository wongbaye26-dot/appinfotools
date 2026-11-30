---
name: appinfotool-project-orchestrator
description: >
  Coordinate AppInfoTool development tasks end to end: read the real Git baseline,
  classify the request into a stage, choose the specialist skills to load, plan
  small verified steps, and gate each stage on tests and evidence. Use when
  starting or resuming a multi-step change in this repository, when a task spans
  parsing/security/report/UI layers, or when the user asks for stage-wise delivery.
---

# AppInfoTool 项目开发总控

## 触发条件

- 用户提出跨文件、跨阶段的需求（例如「加一个分析能力」「重做某页」「接一个 Provider」）。
- 任务涉及多个模块（解析 → 证据 → 报告 → UI/CLI），需要拆阶段。
- 需要判断「现有能力够不够」而不是直接写代码。

## 不适用场景

- 单文件、一次编辑即可完成的文案或配置修正。
- 纯粹解释代码、不产生改动的问答。
- 用户已经点名某个专项 Skill 且范围单一（直接加载那个 Skill，不要套总控）。

## 前置检查（必须先做，缺一项就停下）

1. `git branch --show-current`、`git log --oneline -3`、`git status --short`。
2. `grep '^version:' pubspec.yaml` —— 版本以仓库为准，不相信对话里的数字。
3. 读 `README.md`、`docs/audit/` 最新报告、`docs/product/APPINFOTOOL_V3_PROGRESS.md`。
4. 搜索是否已存在同类实现：`grep -rn "<关键词>" lib packages --include=*.dart`。
5. 确认门禁命令可用：`flutter analyze`、`dart format`、`flutter test`、`python3 -m unittest tool/skills/test_skills.py`。

## 执行工作流

1. **归类**：解析 / 证据 / 安全研判 / 双包对比 / Provider / 报告 / UI / CLI / 发布。
2. **选 Skill**：按 `references/development-workflow.md` 的选择表加载 1–3 个专项 Skill，不要全量加载。
3. **写计划**：把任务拆成可独立验证的步骤，每步写明改哪些文件、用什么测试证明。
4. **先只读**：能靠读代码回答的问题不要改代码；需要改时先说明复用点与影响面。
5. **小步实现**：一次只改一个关注点；每次改动后跑最小相关测试。
6. **阶段验收**：`flutter analyze` → 相关包测试 → 根测试 → 构建（涉及 UI/发布时）。
7. **汇报**：按「结论 / 变更 / 测试证据 / 风险 / 遗留」格式输出，证据必须是真实命令输出。

## 输入要求

- 用户的明确目标与验收标准。
- 当前 Git 基线与版本号（自己查，不假设）。
- 受影响的模块清单。

## 输出要求

- 一份任务清单（含每步验证方式）。
- 实际代码/文档改动。
- 真实测试输出摘要（命令 + 结果），失败必须原样贴出。
- 明确的完成度与未完成项。

## 禁止行为

- 禁止跳过阶段门禁直接进入下一阶段。
- 禁止为了让测试通过而删除测试、放宽断言或跳过 CI。
- 禁止把未验证的推断写成「已完成」。
- 禁止越过既有引擎另写一套解析或判定。

## 失败处理

- 测试失败：先定位是回归还是新代码问题，禁止先改断言。
- 环境缺失（设备、证书、样本）：如实标注未验证，不伪造通过。
- 两个方案都可行时：说明取舍与推荐，等待确认再动大范围重构。

## 测试和验收要求

- 每阶段至少：`flutter analyze` 0 issue + 该阶段相关测试全过。
- 涉及发布：额外要求 `tool/acceptance/run_acceptance.py` 的自动项通过。
- 汇报里必须能回答「改了哪些文件、为什么、怎么证明没破坏旧功能」。

## References

- `references/development-workflow.md`：阶段划分、Skill 选择表、门禁命令。
- `docs/audit/APPINFOTOOL_3.1.0_BASELINE_AUDIT.md`：3.1.0 的真实基线与需求矩阵。
- `docs/skills/README.md`：Skills 与运行时规则的单一事实来源。
