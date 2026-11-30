// 处理**不可信归档**时共用的安全原语。
//
// 单独成包而不是塞进某个具体格式的解析器里：ZIP 解压预算、打开结果分类、
// 结构完整性兜底这些事与「里面装的是 APK 还是 IPA」无关。APK 解析器和 IPA
// 解析器都依赖本包，从而**不必互相依赖**，也不必各写一份（复制一份安全防护
// 意味着两边的阈值会各自漂移）。

export 'src/archive_open.dart';
export 'src/bounded_read.dart';
export 'src/zip_budget.dart';
export 'src/zip_structure.dart';
export 'src/zip_local_entry.dart';
export 'src/file_tree.dart';
