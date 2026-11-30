/// 日志/异常脱敏：任何要落盘或展示给用户的字符串都先过这里。
///
/// Dart 的 RegExp 不支持内联 `(?i)`，需要忽略大小写时必须用 `caseSensitive: false`。
final List<({RegExp pattern, String Function(Match match) replace})> _rules = [
  (pattern: RegExp(r'sk-[A-Za-z0-9_\-]{8,}'), replace: (_) => 'sk-***'),
  (pattern: RegExp(r'ghp_[A-Za-z0-9]{8,}'), replace: (_) => 'ghp_***'),
  (
    pattern: RegExp(r'github_pat_[A-Za-z0-9_]{8,}'),
    replace: (_) => 'github_pat_***'
  ),
  (pattern: RegExp(r'AIza[0-9A-Za-z_\-]{10,}'), replace: (_) => 'AIza***'),
  (
    pattern: RegExp(r'Bearer\s+[A-Za-z0-9._\-]{8,}'),
    replace: (_) => 'Bearer ***'
  ),
  (
    pattern: RegExp(r'(api[_-]?key|token|secret)\s*[:=]\s*[^\s,;"]{8,}',
        caseSensitive: false),
    replace: (match) => '${match.group(1)}=***',
  ),
  (
    pattern: RegExp(
        r'-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z ]*PRIVATE KEY-----'),
    replace: (_) => '***PRIVATE KEY***',
  ),
];

String redactForLog(String input) {
  var output = input;
  for (final rule in _rules) {
    output = output.replaceAllMapped(rule.pattern, rule.replace);
  }
  return output;
}
