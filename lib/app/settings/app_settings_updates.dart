part of 'app_settings_controller.dart';

const _automaticUpdatesKey = 'settings.automaticUpdates';
const _automaticUpdatesMethod = 'update_automatic_updates';

/// 保存自动更新偏好，并将用户选择同步给已打开的窗口。
mixin UpdateSettings
    on Notifier<AppSettings>, SettingsBroadcast, ReceiverNameSettings {
  Future<void> setAutomaticUpdates(bool enabled) async {
    await _settingsLoaded;
    if (!ref.mounted) return;
    final preferences = await SharedPreferences.getInstance();
    if (!await preferences.setBool(_automaticUpdatesKey, enabled)) {
      throw StateError('Could not save automatic update preference');
    }
    if (!ref.mounted) return;
    state = state.copyWith(automaticUpdates: enabled);
    try {
      await _broadcastSettingChange(_automaticUpdatesMethod, enabled);
    } catch (error) {
      debugPrint('Automatic update preference broadcast failed: $error');
    }
  }
}
