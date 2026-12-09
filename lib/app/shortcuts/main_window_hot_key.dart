import 'package:flutter/services.dart';

import 'keyboard_shortcut_binding.dart';

/// 仅 macOS 主引擎调用系统热键，普通字符和仅 Shift 的输入留给前台应用。
class MainWindowHotKey {
  static const _channel = MethodChannel('any_deck/window');

  static KeyboardShortcutBinding get defaultBinding =>
      KeyboardShortcutBinding.isMacOS
      ? const KeyboardShortcutBinding(
          key: LogicalKeyboardKey.digit1,
          meta: true,
          shift: true,
        )
      : KeyboardShortcutBinding.primary(LogicalKeyboardKey.digit1);

  static bool isGlobal(KeyboardShortcutBinding binding) =>
      KeyboardShortcutBinding.isMacOS &&
      binding.isEnabled &&
      (binding.meta || binding.control || binding.alt);

  /// 清除或切换为本地按键时也通知 Runner，释放上一组系统热键。
  static Future<void> register(KeyboardShortcutBinding binding) async {
    if (!KeyboardShortcutBinding.isMacOS) return;
    final key = binding.key;
    final enabled = isGlobal(binding);
    final code = kMacOsToLogicalKey.entries
        .where((entry) => entry.value == key)
        .firstOrNull
        ?.key;
    final success = await _channel.invokeMethod<bool>('setMainWindowHotKey', {
      ...binding.toJson(),
      'enabled': enabled,
      'keyCode': code,
      if (key != null && key.keyId <= 0x10ffff)
        'character': String.fromCharCode(key.keyId),
    });
    if (success != true) throw const HotKeyRegistrationException();
  }
}

/// 系统组合已被占用，或当前键盘布局无法映射该键。
class HotKeyRegistrationException implements Exception {
  const HotKeyRegistrationException();
}
