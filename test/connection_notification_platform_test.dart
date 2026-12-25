import 'dart:async';

import 'package:any_deck/app/settings/app_settings.dart';
import 'package:any_deck/app/settings/app_settings_controller.dart';
import 'package:any_deck/core/device_groups/device_group.dart';
import 'package:any_deck/core/dlna/dlna_player_bridge.dart';
import 'package:any_deck/core/notifications/device_connection_notification_service.dart';
import 'package:any_deck/core/notifications/mac_notification_bridge.dart';
import 'package:any_deck/core/providers/modules/registered_device_model.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shortcut_test_fixture.dart';

/// 保留真实设置加载和跨窗口广播，跳过接收端名称探测。
class _Settings extends AppSettingsController {
  @override
  Future<void> ensureReceiverNames() async {}
}

/// 记录权限检查和发送目标，不触发系统通知。
class _Bridge extends MacNotificationBridge {
  final sent = <String>[];
  final ids = <String>[];
  int checks = 0;
  Completer<bool>? permission;

  @override
  Future<String> getAuthorizationStatus() async {
    checks++;
    return permission == null ? 'authorized' : 'notDetermined';
  }

  @override
  Future<bool> requestAuthorization() => permission!.future;

  @override
  Future<bool> showNotification({
    required String id,
    required String title,
    String body = '',
    String subtitle = '',
    String? iconPath,
    Map<String, dynamic>? payload,
  }) async {
    ids.add(id);
    sent.add(payload!['deviceId'] as String);
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final mocks = ShortcutPlatformMocks();
  setUp(() {
    mocks.setUp();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      DlnaPlayerBridge.channel,
      (_) async => null,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(DlnaPlayerBridge.channel, null),
    );
  });
  tearDown(mocks.tearDown);
  const key = 'settings.deviceConnectNotification';
  const method = 'update_device_connect_notification';
  const android = DeviceGroupPlatform.android;
  const harmony = DeviceGroupPlatform.harmony;
  const ios = DeviceGroupPlatform.ios;
  const platforms = DeviceGroupPlatform.values;

  Future<ProviderContainer> load() async {
    final container = ProviderContainer(
      overrides: [appSettingsProvider.overrideWith(_Settings.new)],
    );
    addTearDown(container.dispose);
    await container.read(appSettingsProvider.notifier).settingsLoaded;
    return container;
  }

  for (final legacy in [null, false, true]) {
    test('旧开关为 $legacy 时三个平台继承原值，单独修改后重启保留', () async {
      SharedPreferences.setMockInitialValues({key: ?legacy});
      final scope = await load();
      final initial = scope.read(appSettingsProvider);
      expect(
        initial.connectionNotificationPlatforms,
        legacy == false ? [] : platforms,
      );
      final controller = scope.read(appSettingsProvider.notifier);
      await controller.setDeviceConnectNotification(ios, legacy == false);
      final saved = (await load()).read(appSettingsProvider);
      expect(
        saved.connectionNotificationPlatforms,
        legacy == false ? [ios] : [android, harmony],
      );
      expect(saved.deviceConnectNotification, isTrue);
      expect(saved.notificationBodyPreview, isTrue);
      expect(saved.harmonyShareNotifications, isTrue);
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getBool(key), legacy);
      expect(preferences.getBool('$key.ios'), legacy == false);
      expect(preferences.containsKey('$key.android'), isFalse);
      expect(preferences.containsKey('$key.harmony'), isFalse);
      final call = mocks.channelCalls.singleWhere((c) => c['method'] == method);
      expect(call['arguments'], {
        'platform': 'ios',
        'enabled': legacy == false,
      });
    });
  }

  test('跨窗口只合并目标平台，忽略未知平台，接收时不写回也不转发', () async {
    final scope = await load();
    const channels = MethodChannel('mixin.one/desktop_multi_window/channels');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in ['android', 'harmony', 'unknown']) {
      final data = await messenger.handlePlatformMessage(
        channels.name,
        channels.codec.encodeMethodCall(
          MethodCall('methodCall', {
            'channel': 'any_deck/settings_main',
            'method': method,
            'arguments': {'platform': name, 'enabled': false},
          }),
        ),
        null,
      );
      if (data != null) channels.codec.decodeEnvelope(data);
    }
    expect(scope.read(appSettingsProvider).connectionNotificationPlatforms, [
      ios,
    ]);
    expect(
      (await SharedPreferences.getInstance()).containsKey('$key.android'),
      isFalse,
    );
    expect(mocks.channelCalls.where((c) => c['method'] == method), isEmpty);
  });

  // 故意让三平台使用相同序列号，只有平台内的重复通道应被合并。
  final devices = [
    for (final platform in platforms)
      RegisteredDevice(
        id: platform.name,
        serial: 'same',
        status: 'device',
        isOnline: true,
        isHarmony: platform == harmony,
        isIos: platform == ios,
      ),
  ];
  const delay = Duration(seconds: 2);
  for (final selected in [
    for (final p in platforms) [p],
    platforms,
    <DeviceGroupPlatform>[],
  ]) {
    testWidgets('仅已开启的平台检查通知权限并发送，启用平台 $selected', (tester) async {
      final bridge = _Bridge();
      addTearDown(bridge.dispose);
      var settings = AppSettings(connectionNotificationPlatforms: selected);
      expect(settings.deviceConnectNotification, selected.isNotEmpty);
      final service = DeviceConnectionNotificationService(
        bridge: bridge,
        settingsGetter: () => settings,
        bodyTextResolver: () => '已连接',
      );
      addTearDown(service.dispose);
      service.onDevicesUpdated([...devices, devices.first.copyWith(id: 'usb')]);
      await tester.pump(delay);
      expect(bridge.sent, [for (final p in selected) p.name]);
      expect(bridge.ids.toSet(), hasLength(selected.length));
      expect(bridge.checks, selected.length);

      settings = const AppSettings();
      service.onDevicesUpdated(devices);
      await tester.pump(delay);
      expect(bridge.sent, hasLength(selected.length));
      service.onDevicesUpdated([]);
      await tester.pump(delay);
      service.onDevicesUpdated(devices);
      await tester.pump(delay);
      expect(bridge.sent.skip(selected.length), ['android', 'harmony', 'ios']);
    });
  }

  testWidgets('授权期间断线重连，只为最新一次连接发送通知', (tester) async {
    final bridge = _Bridge()..permission = Completer<bool>();
    addTearDown(bridge.dispose);
    final service = DeviceConnectionNotificationService(
      bridge: bridge,
      settingsGetter: () => const AppSettings(),
      bodyTextResolver: () => '已连接',
    );
    addTearDown(service.dispose);
    service.onDevicesUpdated([devices.first]);
    await tester.pump(delay);
    service.onDevicesUpdated([]);
    await tester.pump(delay);
    service.onDevicesUpdated([devices.first.copyWith(id: 'new-route')]);
    await tester.pump(delay);
    bridge.permission!.complete(true);
    await tester.pump();
    expect(bridge.sent, ['new-route']);
  });

  testWidgets('等待设置加载，系统授权期间关闭当前平台不再发送', (tester) async {
    final bridge = _Bridge()..permission = Completer<bool>();
    addTearDown(bridge.dispose);
    final ready = Completer<void>();
    var settings = const AppSettings();
    final service = DeviceConnectionNotificationService(
      bridge: bridge,
      settingsGetter: () => settings,
      settingsLoaded: ready.future,
      bodyTextResolver: () => '已连接',
    );
    addTearDown(service.dispose);
    service.onDevicesUpdated(devices);
    await tester.pump(delay);
    expect(bridge.checks, 0);
    settings = const AppSettings(connectionNotificationPlatforms: [ios]);
    ready.complete();
    await tester.pump();
    expect(bridge.checks, 1);
    settings = const AppSettings(connectionNotificationPlatforms: [android]);
    bridge.permission!.complete(true);
    await tester.pump();
    expect(bridge.sent, isEmpty);
  });
}
