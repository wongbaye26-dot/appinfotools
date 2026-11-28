# 阶段 6 报告：F08 离线漏洞情报（本地版）

## 1. 目标与边界

只做**本地数据**：用户导入 OSV JSON 后，按组件坐标与版本区间比对。
明确不做：联网查询、内置 CVE 库、"猜版本"。没有导入数据时界面必须显示
「未检查」，不能显示「无漏洞」——这是本功能的语义底线。

## 2. 交付物

| 路径 | 说明 |
| --- | --- |
| `packages/analysis_model/lib/src/v3/vulnerability.dart` | OSV 解析（数组 / `{"vulns":[…]}` / NDJSON）、区间匹配、启发式版本比较 |
| `lib/utils/vulnerability_store.dart` | 本地库导入/清除/重载（`<支持目录>/vulnerabilities/osv.json`） |
| `lib/utils/vulnerability_scanner.dart` | 读取 `META-INF/maven/**/pom.properties` 坐标，按 purl 匹配 |
| `lib/widgets/vulnerability_panel.dart` | 分析页「安全」Tab 的匹配面板 |
| `lib/pages/setting_page.dart` | 「诊断与日志」卡内的导入/移除入口 |

## 3. 匹配规则

- 只匹配**有版本号**的 Maven 坐标（`groupId:artifactId:version`）；
  `pom.properties` 缺 `version` 时不参与，避免把「未知」变成假阳性。
- OSV 的 Maven 包名 `group:artifact` 归一为 purl 的 `pkg:maven/group/artifact`。
- 区间语义：`introduced <= version < fixed`；`last_affected` 按闭区间；
  `versions[]` 精确匹配。
- 版本比较按 `.`/`-`/`_`/`+` 切段、数字段按数值比 —— **不是完整 semver**，
  预发布排序与生态差异不在范围内（报告里明说）。

## 4. 测试

| 文件 | 条数 | 覆盖 |
| --- | --- | --- |
| `packages/analysis_model/test/v3/vulnerability_test.dart` | 5 | 三种输入、purl 归一、区间边界、白名单、空输入 |
| `test/vulnerability_store_test.dart` | 3 | 导入/计数/重载、坏数据不覆盖、清除 |
| `test/vulnerability_scanner_test.dart` | 2 | 无库=未检查；真实夹具追加坐标后命中 |
| `test/vulnerability_panel_test.dart` | 3 | 未导入/命中/已导入无命中（含边界说明） |

全量 `flutter test`：**2,082 passed / 20 skipped**；`flutter analyze` 无问题。

## 5. 已知限制

1. 只覆盖 Maven 坐标；iOS framework 与无版本的 LibChecker 组件不参与匹配。
2. 不解析 CVSS 向量，`severity` 取 OSV `database_specific.severity` 或原始 score 字符串。
3. 单包最多比对 500 个坐标（`VulnerabilityScanner.maxArtifacts`）。
4. 库文件是整份覆盖式导入，没有增量合并。
5. Windows/Linux 未实机验证。

## 6. 结论

F08 **本地版可用**，语义边界（未检查 ≠ 无漏洞）在 UI 与测试里都被守住；
在线情报与更完整的生态匹配留待后续。
