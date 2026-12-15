// macOS 主窗口独有的侧栏显示偏好。
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

final sidebarVisibleProvider =
    NotifierProvider<DashboardSidebarController, bool>(
      DashboardSidebarController.new,
    );

class DashboardSidebarController extends Notifier<bool> {
  static const _key = 'dashboard.sidebarVisible';
  Future<void> _pending = Future.value();

  @override
  bool build() => true;

  /// 主窗口首帧前恢复，避免已隐藏的侧栏在启动时闪现。
  Future<void> restore() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      if (ref.mounted) state = preferences.getBool(_key) ?? true;
    } catch (error) {
      debugPrint('读取侧栏偏好失败：$error');
    }
  }

  /// 立即响应点击，串行写入保证快速切换时最后一次选择生效。
  Future<void> toggle() {
    final visible = !state;
    state = visible;
    return _pending = _pending.then((_) async {
      try {
        final preferences = await SharedPreferences.getInstance();
        if (!await preferences.setBool(_key, visible)) {
          debugPrint('保存侧栏偏好失败');
        }
      } catch (error) {
        debugPrint('保存侧栏偏好失败：$error');
      }
    });
  }
}

/// 只在窄窗口监听，回到宽窗口后释放，下次进入窄窗口默认使用顶部导航。
final narrowSidebarVisibleProvider =
    NotifierProvider.autoDispose<NarrowSidebarController, bool>(
      NarrowSidebarController.new,
    );

class NarrowSidebarController extends Notifier<bool> {
  @override
  bool build() => false;

  /// 自动折叠不写入偏好，只有用户主动切换时才同步宽窗口的显隐状态。
  void toggle() {
    state = !state;
    if (ref.read(sidebarVisibleProvider) != state) {
      ref.read(sidebarVisibleProvider.notifier).toggle();
    }
  }
}
