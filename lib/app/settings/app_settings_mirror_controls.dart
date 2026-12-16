part of 'app_settings_controller.dart';

const _guideKey = 'settings.mirrorGuides';
const _guideMethod = 'update_mirror_guides';
const _mirrorInputSyncKey = 'settings.mirrorInputSync';
const _mirrorInputSyncMethod = 'update_mirror_input_sync';

/// 统一管理投屏控制栏和输入法偏好，切换这些设置无需重启投屏。
mixin MirrorControlSettings
    on Notifier<AppSettings>, SettingsBroadcast, ReceiverNameSettings {
  /// 同步完整组合，子窗口只应用内存状态。
  Future<void> setMirrorGuide(MirrorGuide guide, bool enabled) async {
    await _settingsLoaded;
    if (!ref.mounted || guide.enabled(state.mirrorGuides) == enabled) return;
    final mask = state.mirrorGuides ^ guide.bit;
    state = state.copyWith(mirrorGuides: mask);
    final preferences = await SharedPreferences.getInstance();
    if (!ref.mounted || state.mirrorGuides != mask) return;
    await preferences.setInt(_guideKey, mask);
    if (!ref.mounted || state.mirrorGuides != mask) return;
    try {
      await _broadcastSettingChange(_guideMethod, mask);
    } catch (error) {
      debugPrint('Failed to broadcast mirror guides: $error');
    }
  }

  Future<void> _receiveGuides(Object? mask) async {
    if (mask is! int || mask < 0 || mask > 7) return;
    await _settingsLoaded;
    if (ref.mounted) state = state.copyWith(mirrorGuides: mask);
  }

  /// 只有发起操作的窗口写入偏好，广播中只包含开关值。
  Future<void> setMirrorInputSync(bool enabled) async {
    await _settingsLoaded;
    if (!ref.mounted || state.mirrorInputSync == enabled) return;
    state = state.copyWith(mirrorInputSync: enabled);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_mirrorInputSyncKey, enabled);
    if (!ref.mounted || state.mirrorInputSync != enabled) return;
    try {
      await _broadcastSettingChange(_mirrorInputSyncMethod, enabled);
    } catch (error) {
      debugPrint('Failed to broadcast mirror input sync: $error');
    }
  }

  /// 等待冷启动加载完成，接收端仅更新内存，避免覆盖新值或循环广播。
  Future<void> _receiveMirrorInputSync(Object? enabled) async {
    if (enabled is! bool) return;
    await _settingsLoaded;
    if (!ref.mounted || state.mirrorInputSync == enabled) return;
    state = state.copyWith(mirrorInputSync: enabled);
  }

  /// 更新投屏标题栏和工具栏是否始终显示，并持久化。
  Future<void> setMirrorControlsAlwaysVisible(
    bool value, {
    bool broadcast = true,
  }) async {
    state = state.copyWith(mirrorControlsAlwaysVisible: value);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(
      AppSettingsController._mirrorControlsAlwaysVisibleKey,
      value,
    );
    if (broadcast) {
      try {
        await _broadcastSettingChange(
          'update_mirror_controls_always_visible',
          value,
        );
      } catch (e) {
        debugPrint('Failed to broadcast mirror controls visibility change: $e');
      }
    }
  }
}
