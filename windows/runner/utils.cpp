#include "utils.h"

#include <flutter_windows.h>
#include <io.h>
#include <stdio.h>
#include <windows.h>

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cwchar>
#include <string>

#include <iostream>

void CreateAndAttachConsole() {
  if (::AllocConsole()) {
    FILE *unused;
    if (freopen_s(&unused, "CONOUT$", "w", stdout)) {
      _dup2(_fileno(stdout), 1);
    }
    if (freopen_s(&unused, "CONOUT$", "w", stderr)) {
      _dup2(_fileno(stdout), 2);
    }
    std::ios::sync_with_stdio();
    FlutterDesktopResyncOutputStreams();
  }
}

namespace {

// 只记录会让进程消失的几类异常，避免把 C++ 的正常异常/调试断点写成噪音。
bool IsFatalCode(DWORD code) {
  switch (code) {
    case EXCEPTION_ACCESS_VIOLATION:
    case EXCEPTION_STACK_OVERFLOW:
    case EXCEPTION_ILLEGAL_INSTRUCTION:
    case EXCEPTION_INT_DIVIDE_BY_ZERO:
    case EXCEPTION_IN_PAGE_ERROR:
    case 0xC0000409:  // STATUS_STACK_BUFFER_OVERRUN / fail-fast
    case 0xC0000374:  // STATUS_HEAP_CORRUPTION
      return true;
    default:
      return false;
  }
}

std::string ModuleNameOf(void* address) {
  HMODULE module = nullptr;
  if (address == nullptr ||
      !::GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
                                GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                            reinterpret_cast<LPCWSTR>(address), &module) ||
      module == nullptr) {
    return "<unknown>";
  }
  wchar_t path[MAX_PATH] = {};
  if (::GetModuleFileNameW(module, path, MAX_PATH) == 0) {
    return "<unknown>";
  }
  const wchar_t* base = ::wcsrchr(path, L'\\');
  return Utf8FromUtf16(base == nullptr ? path : base + 1);
}

namespace {

// 最近窗口消息的环形缓冲；只记 id，不记内容。
constexpr int kMessageRing = 48;
UINT g_message_ring[kMessageRing] = {};
int g_message_pos = 0;

}  // namespace

void LogException(const char* prefix, EXCEPTION_POINTERS* info) {
  if (info == nullptr || info->ExceptionRecord == nullptr) {
    return;
  }
  const EXCEPTION_RECORD* record = info->ExceptionRecord;
  char buffer[512] = {};
  std::snprintf(buffer, sizeof(buffer), "%s code=0x%08lX addr=%p module=%s",
                prefix, static_cast<unsigned long>(record->ExceptionCode),
                record->ExceptionAddress,
                ModuleNameOf(record->ExceptionAddress).c_str());
  AppendNativeTrace(buffer);
}

LONG WINAPI FirstChanceHandler(EXCEPTION_POINTERS* info) {
  if (info != nullptr && info->ExceptionRecord != nullptr &&
      IsFatalCode(info->ExceptionRecord->ExceptionCode)) {
    LogException("crash.first-chance", info);
  }
  return EXCEPTION_CONTINUE_SEARCH;
}

LONG WINAPI UnhandledHandler(EXCEPTION_POINTERS* info) {
  LogException("crash.unhandled", info);
  DumpNativeMessageRing();
  AppendNativeTrace("crash.process-exit");
  // 交回系统：保留用户熟悉的「程序已停止工作」行为，不用我们自己吞掉。
  return EXCEPTION_EXECUTE_HANDLER;
}

void InvalidParameterHandler(const wchar_t* expression, const wchar_t* function,
                             const wchar_t* file, unsigned int line,
                             uintptr_t /*pReserved*/) {
  char buffer[512] = {};
  std::snprintf(buffer, sizeof(buffer),
                "crash.invalid-parameter function=%s file=%s line=%u",
                function == nullptr ? "?" : Utf8FromUtf16(function).c_str(),
                file == nullptr ? "?" : Utf8FromUtf16(file).c_str(), line);
  AppendNativeTrace(buffer);
  DumpNativeMessageRing();
  AppendNativeTrace("crash.process-exit");
  // CRT 的无效参数约定是终止进程；记录之后仍照做，避免半死状态。
  std::abort();
}

}  // namespace

void RecordNativeMessage(UINT message) {
  switch (message) {
    case WM_MOUSEMOVE:
    case WM_NCHITTEST:
    case WM_SETCURSOR:
    case WM_PAINT:
    case WM_ERASEBKGND:
      return;
    default:
      break;
  }
  g_message_ring[g_message_pos] = message;
  g_message_pos = (g_message_pos + 1) % kMessageRing;
}

void DumpNativeMessageRing() {
  std::string line = "crash.msg-ring";
  char item[16] = {};
  for (int i = 0; i < kMessageRing; ++i) {
    const UINT message = g_message_ring[(g_message_pos + i) % kMessageRing];
    if (message == 0) continue;
    std::snprintf(item, sizeof(item), " %03X", message);
    line += item;
  }
  AppendNativeTrace(line.c_str());
}

void ApplyGpuFallbackIfLastRunCrashed() {
  wchar_t temp_path[MAX_PATH] = {};
  const DWORD temp_len = ::GetTempPathW(MAX_PATH, temp_path);
  if (temp_len == 0 || temp_len >= MAX_PATH) return;

  std::wstring marker(temp_path);
  marker += L"AppInfoTool-inflight.flag";

  WIN32_FILE_ATTRIBUTE_DATA attributes = {};
  if (!::GetFileAttributesExW(marker.c_str(), GetFileExInfoStandard,
                              &attributes)) {
    return;
  }

  // 只看最近 24 小时：更早的标记更可能是任务管理器强杀留下的，不该永久
  // 把用户按在软件渲染上。
  FILETIME now = {};
  ::GetSystemTimeAsFileTime(&now);
  ULARGE_INTEGER now_value = {};
  now_value.LowPart = now.dwLowDateTime;
  now_value.HighPart = now.dwHighDateTime;
  ULARGE_INTEGER marker_value = {};
  marker_value.LowPart = attributes.ftLastWriteTime.dwLowDateTime;
  marker_value.HighPart = attributes.ftLastWriteTime.dwHighDateTime;
  const ULONGLONG one_day = 24ULL * 60 * 60 * 10 * 1000 * 1000;
  if (now_value.QuadPart > marker_value.QuadPart &&
      now_value.QuadPart - marker_value.QuadPart > one_day) {
    return;
  }

  // 用户显式设过引擎开关就尊重用户。
  wchar_t existing[16] = {};
  if (::GetEnvironmentVariableW(L"FLUTTER_ENGINE_SWITCHES", existing, 16) > 0) {
    AppendNativeTrace("native.gpu-fallback-skipped-user-switch");
    return;
  }

  _wputenv_s(L"FLUTTER_ENGINE_SWITCHES", L"1");
  _wputenv_s(L"FLUTTER_ENGINE_SWITCH_1", L"enable-software-rendering");
  AppendNativeTrace("native.gpu-fallback-software-rendering");
}

void InstallCrashDiagnostics() {
  ::AddVectoredExceptionHandler(1, FirstChanceHandler);
  ::SetUnhandledExceptionFilter(UnhandledHandler);
  _set_invalid_parameter_handler(InvalidParameterHandler);
}

void AppendNativeTrace(const char* message) {
  wchar_t temp_path[MAX_PATH] = {};
  const DWORD temp_len = ::GetTempPathW(MAX_PATH, temp_path);
  if (temp_len == 0 || temp_len >= MAX_PATH) {
    return;
  }
  std::wstring file_path(temp_path);
  file_path += L"AppInfoTool-native.log";

  // 只用最朴素的 "a" 模式：带 `ccs=UTF-8` 的模式串在部分 CRT 上会走到
  // 无效参数处理（fast-fail 0xC0000409），而这里写出的本来就只有 ASCII。
  FILE* file = nullptr;
  if (::_wfopen_s(&file, file_path.c_str(), L"a") != 0 || file == nullptr) {
    return;
  }
  SYSTEMTIME now;
  ::GetLocalTime(&now);
  std::fprintf(file, "%04d-%02d-%02d %02d:%02d:%02d.%03d %s\n", now.wYear,
               now.wMonth, now.wDay, now.wHour, now.wMinute, now.wSecond,
               now.wMilliseconds, message);
  std::fclose(file);
}

std::vector<std::string> GetCommandLineArguments() {
  // Convert the UTF-16 command line arguments to UTF-8 for the Engine to use.
  int argc;
  wchar_t** argv = ::CommandLineToArgvW(::GetCommandLineW(), &argc);
  if (argv == nullptr) {
    return std::vector<std::string>();
  }

  std::vector<std::string> command_line_arguments;

  // Skip the first argument as it's the binary name.
  for (int i = 1; i < argc; i++) {
    command_line_arguments.push_back(Utf8FromUtf16(argv[i]));
  }

  ::LocalFree(argv);

  return command_line_arguments;
}

std::string Utf8FromUtf16(const wchar_t* utf16_string) {
  if (utf16_string == nullptr) {
    return std::string();
  }
  int target_length = ::WideCharToMultiByte(
      CP_UTF8, WC_ERR_INVALID_CHARS, utf16_string,
      -1, nullptr, 0, nullptr, nullptr)
    -1; // remove the trailing null character
  int input_length = (int)wcslen(utf16_string);
  std::string utf8_string;
  if (target_length <= 0 || target_length > utf8_string.max_size()) {
    return utf8_string;
  }
  utf8_string.resize(target_length);
  int converted_length = ::WideCharToMultiByte(
      CP_UTF8, WC_ERR_INVALID_CHARS, utf16_string,
      input_length, utf8_string.data(), target_length, nullptr, nullptr);
  if (converted_length == 0) {
    return std::string();
  }
  return utf8_string;
}
