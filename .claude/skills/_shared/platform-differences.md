# Android / iOS 差异（分析时不能互相套用）

版本：1.0.0

## 1. 清单与声明

| 维度 | Android | iOS |
|---|---|---|
| 权限声明 | `AndroidManifest.xml` 的 `uses-permission`，有 `protectionLevel` 与 SDK 门限 | `Info.plist` 的 `NS*UsageDescription`；系统权限由运行时弹窗授予，没有 protectionLevel |
| 组件暴露 | `exported` / `intent-filter` / `provider.grantUriPermissions` | URL Scheme、Universal Links、`NSExtension`、`UIBackgroundModes` |
| 隐私清单 | 无 | `PrivacyInfo.xcprivacy`（required reason APIs） |
| 明文流量 | `networkSecurityConfig`（API 24+ 起覆盖 `usesCleartextTraffic`） | ATS：`NSAllowsArbitraryLoads` + 例外域 |

## 2. 代码与产物

| 维度 | Android | iOS |
|---|---|---|
| 可执行代码 | `classes*.dex` | 主 Mach-O（`Payload/<App>.app/<App>`） |
| 原生库 | `lib/**/*.so`（ELF） | `Frameworks/*.framework`、`*.dylib`（Mach-O） |
| 调用关系 | DEX 类级调用图（`DexCallGraphBuilder`） | ARM64 BL/B 直接调用（`IosCallGraphBuilder`），ObjC 派发不可见 |
| 资源 | `resources.arsc` + `res/` | `Assets.car`（deepmap2 约 50% 可解）、`*.lproj` |
| 签名 | v1/v2/v3/v3.1 方案 + 证书链 | `_CodeSignature/CodeResources` + `embedded.mobileprovision` + 证书链 |
| 加固形态 | DEX 加密、壳、动态加载 | 二进制加密（`LC_ENCRYPTION_INFO`）、越狱检测、注入 dylib |

## 3. 结论措辞差异

- Android 的「字符串命中」常来自混淆后的常量池，噪声更高；必须配合 `dexMethodReference` 才升级。
- iOS 的 ObjC 方法调用在静态二进制里是 `objc_msgSend` 的 selector 字符串，**不能**据此断言调用关系；
  Swift 的 witness table 同样不可见。两者都只能给 `CAPABILITY_ONLY`。
- iOS 加密二进制（`cryptid=1`）无法读 `__text`，调用图必然为空 —— 这是 `UNKNOWN`，不是「没有调用」。
