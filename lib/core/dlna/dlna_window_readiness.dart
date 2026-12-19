import 'dart:async';

/// 等待回退窗口注册通道，允许冷启动延迟，但限制总等待时长。
Future<bool> waitForDlnaWindowReady(
  Future<bool?> Function() probe, {
  Duration timeout = const Duration(seconds: 10),
  bool Function()? isCurrent,
  Duration interval = const Duration(milliseconds: 250),
}) async {
  final watch = Stopwatch()..start();
  while (watch.elapsed < timeout && (isCurrent?.call() ?? true)) {
    final remaining = timeout - watch.elapsed;
    try {
      // 单次调用无响应时仍需及时感知手机 Stop 或换源。
      const limit = Duration(milliseconds: 500);
      final wait = remaining < limit ? remaining : limit;
      if (await probe().timeout(wait) == true) return true;
    } catch (_) {
      // 子窗口尚未注册通道时允许重试，不将瞬时 MissingPlugin 当作失败。
    }
    final delay = timeout - watch.elapsed;
    if (delay <= Duration.zero) break;
    await Future<void>.delayed(delay < interval ? delay : interval);
  }
  return false;
}

/// 只重试窗口握手，两个窗口共享原有的 10 秒等待预算。媒体播放失败不重试。
Future<T?> startDlnaWindow<T extends Object>({
  required Future<T> Function() create,
  required Future<bool?> Function(T) probe,
  required Future<void> Function(T) discard,
  required bool Function() isCurrent,
  Duration attemptTimeout = const Duration(seconds: 5),
}) async {
  for (var attempt = 0; attempt < 2 && isCurrent(); attempt++) {
    final window = await create();
    final ready = await waitForDlnaWindowReady(
      () => probe(window),
      isCurrent: isCurrent,
      timeout: attemptTimeout,
    );
    if (ready && isCurrent()) return window;
    await discard(window);
  }
  return null;
}
