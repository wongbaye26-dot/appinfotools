# Provider 安全

## Key 存储

- macOS：Keychain；Windows：Credential Manager；Linux：Secret Service（libsecret）。
- 不存 shared_preferences / 不存明文文件 / 不进 git。
- 读取失败时要求重新输入，不静默回退明文。

## 传输

- 仅 https；禁止 http（本机调试除外且需显式开关）。
- 证书校验不可关闭（不要 `badCertificateCallback` 放行）。

## 审计

- 每次请求记录：provider、model、tokens、耗时、状态、证据条数。
- 不记录：Key、完整 prompt、证据正文、响应全文。

## 供应链

- 模型/端点变更需在设置页显示；不自动切换 Provider。
- 未知 OpenAI-Compatible 端点提示「由你自行确认可信」。
