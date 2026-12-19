// 验证 macOS 全局唤起键的默认值、冲突保护和主引擎边界。
import 'package:any_deck/app/settings/app_settings.dart';
import 'package:any_deck/app/settings/app_settings_controller.dart';
import 'package:any_deck/app/shortcuts/main_window_hot_key.dart';
import 'package:any_deck/app/shortcuts/mirror_shortcut.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shortcut_test_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final platform = ShortcutPlatformMocks();
  const channel = MethodChannel('any_deck/window');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <Map>[];
  var accepted = true;

  setUp(() {
    platform.setUp();
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    accepted = true;
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'setMainWindowHotKey');
      calls.add(call.arguments as Map);
      return accepted;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
    platform.tearDown();
  });

  ProviderContainer create(String id) {
    final container = ProviderContainer(
      overrides: [
        appSettingsProvider.overrideWith(ShortcutTestSettings.new),
        windowIdProvider.overrideWithValue(id),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('默认 ⌘⇧1，保留旧自定义、显式 ⌘1 与禁用配置', () {
    expect(const AppSettings().mainWindowBinding.label(), '⌘⇧1');
    expect(
      const AppSettings(showWindowShortcutKey: '5').mainWindowBinding.label(),
      '⌘5',
    );
    const old = KeyboardShortcutBinding(
      key: LogicalKeyboardKey.digit1,
      meta: true,
    );
    expect(const AppSettings(mainWindowShortcut: old).mainWindowBinding, old);
    expect(
      const AppSettings(mainWindowShortcut: KeyboardShortcutBinding.disabled())
          .mainWindowBinding
          .isEnabled,
      false,
    );
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    expect(const AppSettings().mainWindowBinding.label(), 'Ctrl+1');
  });

  test('主引擎改绑失败保留原配置，清除时注销，子引擎不抢占', () async {
    final main = create('');
    final controller = main.read(appSettingsProvider.notifier);
    final binding = MainWindowHotKey.defaultBinding;
    await controller.setMainWindowShortcut(binding);
    expect(calls.single, containsPair('character', '1'));
    expect(calls.single['meta'], true);
    expect(calls.single['shift'], true);
    accepted = false;
    await expectLater(
      controller.setMainWindowShortcut(
        const KeyboardShortcutBinding(key: LogicalKeyboardKey.f8, meta: true),
      ),
      throwsA(isA<HotKeyRegistrationException>()),
    );
    expect(calls.last['keyCode'], 100);
    expect(main.read(appSettingsProvider).mainWindowBinding, binding);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(mainWindowShortcutPreferenceKey), binding.encode());
    accepted = true;
    await controller.setMainWindowShortcut(
      const KeyboardShortcutBinding.disabled(),
    );
    expect(calls.last['enabled'], false);
    await create('mirror')
        .read(appSettingsProvider.notifier)
        .setMainWindowShortcut(binding, broadcast: false);
    expect(calls, hasLength(3));
  });

  test('Windows 保留默认本地快捷键，显式组合使用 Win32 键码', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await MainWindowHotKey.register(MainWindowHotKey.defaultBinding);
    expect(calls.single['enabled'], isFalse);
    const binding = KeyboardShortcutBinding(
      key: LogicalKeyboardKey.f8,
      control: true,
      shift: true,
    );
    await MainWindowHotKey.register(binding);
    expect(calls.last['enabled'], isTrue);
    expect(calls.last['keyCode'], 0x77);
    accepted = false;
    await expectLater(MainWindowHotKey.register(binding),
        throwsA(isA<HotKeyRegistrationException>()));
    accepted = true;
    await MainWindowHotKey.register(const KeyboardShortcutBinding.disabled());
    expect(calls.last['enabled'], isFalse);
  });

  test('全局键与投屏双向互斥，普通单键仅本地响应', () {
    const settings = AppSettings();
    expect(
      settings.shortcutConflict(
        settings.mainWindowBinding,
        mirrorAction: MirrorShortcut.home,
      ),
      'mainWindowShortcut',
    );
    expect(
      settings.shortcutConflict(
        settings.mirrorShortcuts.bindingFor(MirrorShortcut.home),
      ),
      MirrorShortcut.home.labelKey,
    );
    expect(
      MainWindowHotKey.isGlobal(
        const KeyboardShortcutBinding(key: LogicalKeyboardKey.keyA),
      ),
      false,
    );
  });
}
