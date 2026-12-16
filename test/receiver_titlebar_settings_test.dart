import 'dart:io';

import 'package:any_deck/app/settings/app_settings_controller.dart';
import 'package:any_deck/core/dlna/dlna_player_bridge.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/shortcut_test_fixture.dart';

/// 保留真实偏好加载和跨窗口同步，跳过接收端网络探测。
class _Settings extends AppSettingsController {
  @override
  Future<void> ensureReceiverNames() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final platform = ShortcutPlatformMocks();
  setUp(platform.setUp);
  tearDown(platform.tearDown);

  test('视频失焦默认隐藏标题栏，关闭后立即同步并在重启后保留', () async {
    final calls = <bool>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = DlnaPlayerBridge.channel;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'setHideTitlebarOnBlur') {
        calls.add(call.arguments as bool);
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    Future<ProviderContainer> load() async {
      final scope = ProviderContainer(
        overrides: [appSettingsProvider.overrideWith(_Settings.new)],
      );
      addTearDown(scope.dispose);
      await scope.read(appSettingsProvider.notifier).settingsLoaded;
      return scope;
    }

    final first = await load();
    expect(first.read(appSettingsProvider).hideReceiverTitlebarOnBlur, isTrue);
    await first
        .read(appSettingsProvider.notifier)
        .setHideReceiverTitlebarOnBlur(false);
    final settings = first.read(appSettingsProvider);
    expect(settings.hideReceiverTitlebarOnBlur, isFalse);
    expect(settings.mirrorControlsAlwaysVisible, isFalse);
    final next = await load();
    expect(next.read(appSettingsProvider).hideReceiverTitlebarOnBlur, isFalse);
    if (Platform.isMacOS) expect(calls, [true, false, false]);
  });
}
