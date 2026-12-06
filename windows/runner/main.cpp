#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "single_instance.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // 在创建窗口和 Flutter 引擎之前装好崩溃诊断：最大化时引擎里的崩溃
  // 不会留下 Dart 堆栈，只能靠这里把异常码与模块名写进轨迹文件。
  InstallCrashDiagnostics();
  AppendNativeTrace("native.diagnostics-installed");
  ApplyGpuFallbackIfLastRunCrashed();

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  // Windows 最大化窗口时闪退：崩溃发生在引擎的 GPU 路径，而不是 Dart 代码
  // —— rc.4 的阶段轨迹能走到 `overview.build 2048x1089`，之后进程直接被
  // 杀掉，没有任何 Dart 异常。Flutter 3.47 在 Windows 默认启用 Impeller，
  // 部分驱动在交换链重建（最大化/还原）时会崩。
  //
  // 默认切回 Skia + ANGLE：稳定优先。需要对比 Impeller 性能时设环境变量
  // APPINFOTOOL_IMPELLER=1 重新打开，不需要重新发版。
  wchar_t impeller_env[8] = {};
  const DWORD impeller_len =
      ::GetEnvironmentVariableW(L"APPINFOTOOL_IMPELLER", impeller_env, 8);
  const bool use_impeller =
      impeller_len == 1 && impeller_env[0] == L'1';
  project.set_impeller_switch(use_impeller ? flutter::ImpellerSwitch::Enabled
                                           : flutter::ImpellerSwitch::Disabled);

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  // 单实例：第二次双击 .apk / .ipa 时，参数交给已经在跑的那个窗口，
  // 本进程直接退出 —— 否则每双击一次就多一个窗口。
  //
  // **必须在 `std::move` 之前**：转发要用到参数，移动之后就只剩空壳。
  if (!single_instance::Acquire(command_line_arguments)) {
    ::CoUninitialize();
    return EXIT_SUCCESS;
  }

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"AppInfoTool", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
