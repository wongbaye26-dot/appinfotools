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

#endif  // RUNNER_UTILS_H_
