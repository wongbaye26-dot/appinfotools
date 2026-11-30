/// 只重试「幂等且很可能恢复」的失败：429 / 5xx / 网络 / 超时。
/// 鉴权与格式错误重试没有意义，反而会放大账单。
class RetryPolicy {
  const RetryPolicy({
    this.maxAttempts = 3,
    this.baseDelay = const Duration(seconds: 1),
    this.maxDelay = const Duration(seconds: 8),
  }) : assert(maxAttempts >= 1);

  final int maxAttempts;
  final Duration baseDelay;
  final Duration maxDelay;

  Duration delayFor(int attempt, Duration? retryAfter) {
    if (retryAfter != null) {
      return retryAfter > maxDelay ? maxDelay : retryAfter;
    }
    final millis = baseDelay.inMilliseconds * (1 << (attempt - 1));
    return Duration(
        milliseconds: millis > maxDelay.inMilliseconds
            ? maxDelay.inMilliseconds
            : millis);
  }
}
