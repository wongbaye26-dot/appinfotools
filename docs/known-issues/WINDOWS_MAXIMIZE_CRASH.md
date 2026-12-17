# Windows：最大化窗口后进程闪退（上游嵌入器缺陷）

状态：**未修复，等待上游**（用户 2026-12-07 决定走「等 Flutter 修复」路线）；3.1.0-rc.16 起实验性屏蔽 UIA 无障碍接口，**尚未实机确认**
影响版本：3.1.0-rc.4 ~ 3.1.0-rc.15（Windows 10/11，release 构建）确认复现；3.1.0-rc.16 起该路径被实验性屏蔽，是否仍复现待实机验证
上游 issue：[flutter/flutter#192220](https://github.com/flutter/flutter/issues/192220)（2026-09 开，P1，至今 open）

## 现象

- 解析一个 APK/IPA 之后，把窗口**最大化**（或双击标题栏），1–6 秒内进程直接消失，没有任何 Dart 异常。
- 空窗口启动后最大化同样复现；macOS 在相同尺寸下不崩。
- 崩溃后 `%TEMP%\AppInfoTool-native.log` 会留下：

```
WM_SIZE queued ...
crash.first-chance code=0xC0000005 addr=00007FFA8B91D0E6 module=flutter_windows.dll
crash.unhandled 同址 crash.process-exit
```

## 根因

崩溃发生在 Flutter Windows 嵌入器 `flutter_windows.dll`，不在本项目的 Dart 代码：

- 3.50.2 引擎产物中，崩溃点对应 `RVA 0x3D0E6`，所在函数 `RVA 0x3D02C–0x3D340`。
- 该处反汇编为：

```
callq  *slot 0x10        ; 取对象
testq  %rax,%rax
je     ...               ; 判了对象为空
movq   0x20(%rax),%rax   ; obj->field_20
movl   0x48(%rax),%eax   ; [null+0x48] ← 崩溃
```

即：对象非空，但它的成员 `+0x20` 为空，下一行直接解引用。属于嵌入器自身的空指针缺陷。

## 已验证无效的规避

| 尝试 | 版本 | 结果 |
|---|---|---|
| 关闭 Impeller | rc.7 | 仍崩 |
| 强制软件渲染 | rc.13（自动降级） | 仍崩，日志确认走了 software rendering |
| 点阵背景降为单次 `drawPoints` | rc.11 | 仍崩 |
| 图片解码前校验尺寸 | rc.5 | 仍崩 |
| `WM_SIZE` 改异步 `SetWindowPos` | rc.10 | 仍崩 |
| 不把 `WM_ACTIVATE` 转发给引擎 | rc.15 | 仍崩，日志有 `wm_activate.skipped` |
| 升级 Flutter 3.47.7 → 3.50.2 | rc.14 | 仍崩（同址） |
| 屏蔽 UIA 无障碍接口（顶层窗口与 Flutter 子窗口的 `WM_GETOBJECT` 都不再交给引擎） | rc.16 | **未实机确认**；依据是崩溃发生在语义树更新路径。副作用：屏幕阅读器读不到界面，设 `APPINFOTOOL_UIA=1` 可恢复无障碍 |

另：`DartProject::set_accessibility_mode` 只有 `Default/IAccessible/IAccessibleEx`，没有 `None`；`AccessibilityPlugin` 在 `flutter_windows_engine.cc:257` 无条件创建，runner 侧没有开关可以关掉这条路径。

## 用户侧规避

- 最大化入口暂时不可用：请使用默认窗口尺寸，或手动拖拽边框放大；如果拖到接近全屏也崩，请保持窗口小于屏幕工作区。
- 崩溃后重新启动会出现「上次未正常退出」的轨迹弹窗（rc.4 起），可复制诊断信息。
- 已开启「上次崩溃后自动回退软件渲染」只是诊断措施，不能避免本崩溃。
- 3.1.0-rc.16 起默认屏蔽 UIA（屏幕阅读器不可用）；如需无障碍，设置环境变量 `APPINFOTOOL_UIA=1` 启动，但最大化闪退可能复现。

## 解除条件

`flutter/flutter#192220` 关闭并进入 stable 后，升级 Flutter、重跑 Windows 实机最大化验证，再移除本条限制。升级前不要删除本节，避免把已知缺陷当成普通回归。
