import 'dart:async';

import 'package:any_deck/app/settings/app_settings_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/shortcut_test_fixture.dart';

/// 使用真实偏好加载和写入，隔离接收端的网络探测。
class _Settings extends AppSettingsController {
  @override
  Future<void> ensureReceiverNames() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final platform = ShortcutPlatformMocks();
  setUp(platform.setUp);
  tearDown(platform.tearDown);

  test('加载前不启动更新，旧配置默认开启，关闭后重开仍关闭', () async {
    Future<ProviderContainer> load() async {
      final scope = ProviderContainer(
        overrides: [appSettingsProvider.overrideWith(_Settings.new)],
      );
      addTearDown(scope.dispose);
      final loaded = Completer<void>();
      scope.listen(appSettingsProvider, (_, _) {
        if (!loaded.isCompleted) loaded.complete();
      });
      expect(scope.read(appSettingsProvider).automaticUpdates, isFalse);
      await loaded.future;
      return scope;
    }

    final first = await load();
    expect(first.read(appSettingsProvider).automaticUpdates, isTrue);
    await first.read(appSettingsProvider.notifier).setAutomaticUpdates(false);
    expect((await load()).read(appSettingsProvider).automaticUpdates, isFalse);
  });
}
