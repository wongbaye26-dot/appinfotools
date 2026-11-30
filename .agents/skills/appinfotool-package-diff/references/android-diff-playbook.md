# Android 对比要点

## 加固包

- DEX 头异常、类名 `Lcom/stub/...`、`libjiagu*.so`、`libDexHelper*.so`。
- 组件数量骤减、`application` 类被替换。
- 结论：PACKING；原有安全发现降级为 UNKNOWN，不沿用。

## 重打包

- 签名证书变化（subject/serial/SHA-256）。
- `META-INF` 条目变化、v2/v3 方案缺失。
- 结论：SIGNATURE；是否恶意不下结论。

## 常规版本

- 权限新增/移除、exported 变化、SDK 新增、native ABI 变化。
- 每条差异附两侧 Evidence ID。
