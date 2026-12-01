import 'dart:math';

/// 主窗口为每次 App 启动生成一个匿名实例 ID，连续发现与收发使用同一 ID。
/// 它只用于本次运行的设备去重，不参与认证或跨启动持久化。
abstract final class ShareLocalInstance {
  static final String id = _create();

  static String _create() {
    final random = Random.secure();
    return List.generate(
      4,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join().toUpperCase();
  }
}
