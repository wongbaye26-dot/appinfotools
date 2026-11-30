# iOS 对比要点

## 重签名

- 证书链、Team ID、provisioning profile（UUID/团队/过期）。
- entitlements 增删（`get-task-allow`、`application-identifier`）。
- CodeResources 条目变化。
- 结论：SIGNATURE；`toolUnavailable` 时只能 NOT_VERIFIED。

## 结构变化

- 嵌套 framework 增删、dylib 列表变化。
- Info.plist：ATS、URL schemes、后台模式。
- 扩展（appex）单独比较。

## 限制

- 本仓库无真实重签名样本时，只能以合成/结构对比测试，必须标注未覆盖真实样本。
