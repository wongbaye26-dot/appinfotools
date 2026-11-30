# Stage 7 — AI 设置 / 任务 / 结果 UI

日期：2026-11-30 · 分支 `feature/3.1.0-ai-security`

## 结论

**PARTIAL → 验收 A19 通过、A20 部分通过。** 设置、单包任务、对比任务与结果视图已可用；结果**不落盘**，因此没有「历史记录」页 —— 这是本阶段唯一主动缩小的范围，理由见下。

## 交付

| 文件 | 作用 |
|---|---|
| `lib/models/ai/ai_provider_settings.dart` | Provider 种类、默认端点/模型、配置 JSON（**不含 Key**）、会话 Key |
| `lib/utils/ai_analysis_service.dart` | 配置 + Key → Provider；单包/对比取证并调编排器 |
| `lib/widgets/ai_analysis_dialog.dart` | 进度、错误、结果三种状态；未配置时给指引 |
| `lib/widgets/ai_report_view.dart` | 总体结论、六族、严重度/置信度、证据 id、缺口、覆盖限制、拒绝卡 |
| `lib/pages/setting_page.dart` | 「AI 研判」分节：服务商、端点、模型、Key、应用 |
| `lib/pages/info_page.dart` | 页头 AI 按钮（无分析结果时禁用） |
| `lib/ui/diff/diff_page.dart` | 对比页「AI 研判」按钮（两侧可比时才出现） |
| `lib/config.dart` | `ai_provider`（JSON，键仅 kind/baseUrl/model） |

## 三个决定

1. **Key 不落盘**：进内存单例，重启即失效。没有引入 `flutter_secure_storage`（Linux 需要 libsecret，属于新的系统依赖）；设置页把这条限制直接印在输入框下。
2. **结果不落盘**：AI 结论带时间与模型版本，持久化后很容易被当成「对当前包的结论」引用。历史/归档留到有明确需求时再做，并应连同证据包一起存，否则无法复核。当前会话内可重复查看，关闭即丢弃。
3. **入口不放临时 Key 输入**：未配置时只提示去设置页。临时输入会被用户当成已配置，下次重启又静默失效。

## 测试

- `test/ai_provider_settings_test.dart` 5 条（默认值、JSON 不含 Key、未知 kind 回落、空 Key 不建 Provider、会话凭据可清除）。
- `test/ai_analysis_service_test.dart` 2 条（无 Key 抛 `provider_error` 且不发请求；证据不足返回拒绝且 Provider 零调用）。
- `test/ai_report_view_test.dart` 2 条（族/证据/缺口/覆盖；拒绝态不展示族结论）。
- 全量：**2,151 passed / 21 skipped**；`flutter analyze` 0 issue。

## 已知限制

- 无历史记录页（见决定 2）。
- 未做「测试连接」按钮：一次最小请求也要计费，留作显式操作更合适。
- 报告（Markdown/JSON/HTML）尚未包含 AI 研判段落；AI 结果目前只在界面内。
- 对比入口只对「两侧都能解析」的包显示；一侧缺失时不出现按钮，而不是点了再报错。

## 下一步

Stage 8：CLI `ai` 子命令、报告集成、i18n 收口与回归。
