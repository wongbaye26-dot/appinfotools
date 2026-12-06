#ifndef RUNNER_UTILS_H_
#define RUNNER_UTILS_H_

#include <string>
#include <vector>

// Creates a console for the process, and redirects stdout and stderr to
// it for both the runner and the Flutter library.
void CreateAndAttachConsole();

// Takes a null-terminated wchar_t* encoded in UTF-16 and returns a std::string
// encoded in UTF-8. Returns an empty std::string on failure.
std::string Utf8FromUtf16(const wchar_t* utf16_string);

// Gets the command line arguments passed in as a std::vector<std::string>,
// encoded in UTF-8. Returns an empty std::vector<std::string> on failure.
std::vector<std::string> GetCommandLineArguments();

// 把一行原生侧事件追加到 `%TEMP%\AppInfoTool-native.log`。
//
// 为什么需要它：窗口最大化时的崩溃发生在原生/引擎层，Dart 的 RunTrace
// 只能证明「最后一次构建已开始」，无法区分「WM_SIZE 里 MoveWindow 时崩」
// 和「Flutter 自己重绘时崩」。这两者要修的地方完全不同。
void AppendNativeTrace(const char* message);

// 装一层「崩溃时把原因写进轨迹文件」的兜底。
//
// 为什么：Windows 上 0xC0000409 / 访问冲突可能发生在引擎里，Dart 层既不会
// 抛异常也看不到堆栈。这里注册向量化异常处理器与未处理异常过滤器，把异常码、
// 故障地址和**所在模块**写进同一个日志；没有模块名就只能猜是显卡还是引擎。
void InstallCrashDiagnostics();

#endif  // RUNNER_UTILS_H_
