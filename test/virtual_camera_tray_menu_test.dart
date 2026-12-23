import 'dart:async';
import 'dart:io';

import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/window/desktop_window_manager_service.dart';
import 'package:any_deck/app/window/virtual_camera_tray_menu.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/mcp/models/mcp_server_config.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/core/virtual_camera/virtual_camera_controller.dart';
import 'package:any_deck/features/control/controller/virtual_camera_source.dart';
import 'package:any_deck/features/mcp/controller/mcp_server_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tray_manager/tray_manager.dart';

import 'support/shortcut_test_fixture.dart';

/// 托盘测试只走摄像头操作，保持 MCP 服务关闭。
class _IdleMcp extends McpServerNotifier {
  @override
  McpServerState build() => const McpServerState(
    isRunning: false,
    statusText: '',
    config: McpServerConfig(),
    registeredTools: [],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('anydeck/virtual_camera');
  const phone = DiscoveredDevice(
    id: 'adb-R5GL123456-token._adb-tls-connect._tcp',
    status: 'device',
    model: 'SM_F9710',
  );
  const other = DiscoveredDevice(
    id: 'usb-987654',
    status: 'device',
    model: 'Pixel',
  );
  const zh = AppLocalizations(Locale('zh'));
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late ProviderContainer container;
  late VirtualCameraTrayMenu menu;
  late Map<String, DiscoveredDevice> phones;
  late Map<String, Object> status;
  late List<MethodCall> calls;
  Completer<void>? reading;

  List<MethodCall> configurations() =>
      calls.where((call) => call.method == 'configure').toList();

  Future<void> click(MenuItem item) async {
    expect(item.disabled, isFalse);
    item.onClick!(item);
    // tray_manager 的回调返回 void，先让通道回调和后续异步操作执行完。
    await Future<void>.delayed(Duration.zero);
    await container.pump();
  }

  setUp(() {
    calls = [];
    reading = null;
    phones = {phone.id: phone};
    status = {
      'supported': true,
      'installed': true,
      'activation': 'ready',
      'enabled': false,
    };
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'status') await reading?.future;
      if (call.method == 'configure') {
        // 真实协调器在关闭共享后仍保留最后一次配置的手机和镜头。
        status.addAll(Map<String, Object>.from(call.arguments as Map));
      }
      return status;
    });
    container = ProviderContainer.test(
      overrides: [
        mcpServerProvider.overrideWith(_IdleMcp.new),
        cameraPhonesProvider.overrideWith((_) => phones),
        deviceSdkVersionProvider(phone.id).overrideWith((_) => 36),
        deviceSdkVersionProvider(other.id).overrideWith((_) => 31),
        deviceSdkVersionProvider('old').overrideWith((_) => 30),
        virtualCameraHostProvider.overrideWithValue(true),
        virtualCameraPathsProvider.overrideWith(
          (_) async => {'adbPath': '/adb', 'jarPath': '/server'},
        ),
      ],
    );
    menu = VirtualCameraTrayMenu(container, zh);
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('多手机先选择再开启，菜单隐藏无线服务名，交接仍使用完整连接 ID', () async {
    phones[other.id] = other;
    var items = await menu.items();
    expect(items.first.disabled, isTrue);
    expect(items.last.label, '选择手机和镜头');
    final options = items.last.submenu!.items!;
    expect(options.map((entry) => entry.label), [
      'SM F9710 · 后置镜头',
      'SM F9710 · 前置镜头',
      'Pixel · 后置镜头',
      'Pixel · 前置镜头',
    ]);
    await click(options[1]);
    expect(configurations(), isEmpty);
    items = await menu.items();
    expect(items.first.label, '开启摄像头共享');
    expect(items.last.label, 'SM F9710 · 前置镜头');
    expect(items.last.submenu!.items![1].checked, isTrue);
    expect(container.read(settingsCameraDeviceProvider), phone.id);
    await click(items.first);
    final args = configurations().single.arguments;
    expect(args['enabled'], isTrue);
    expect(args['deviceId'], phone.id);
    expect(args['front'], isTrue);
    expect(args['labels']['device'], 'SM F9710');
    items = await menu.items();
    expect(items.first.label, '关闭摄像头共享');
    await click(items.last.submenu!.items![2]);
    expect(configurations().last.arguments['deviceId'], other.id);
    expect(configurations().last.arguments['front'], isFalse);
    expect((await menu.items()).last.label, 'Pixel · 后置镜头');
    await click((await menu.items()).first);
    expect(configurations().last.arguments, {'enabled': false});
    expect((await menu.items()).last.label, 'Pixel · 后置镜头');
    await container.pump();
    expect(container.read(virtualCameraProvider.exists), isFalse);
  });

  test('共享中的来源优先于设置页正在查看的手机，原生换镜头后下次展开即同步', () async {
    phones[other.id] = other;
    status.addAll({'deviceId': phone.id, 'enabled': true, 'front': true});
    container.read(virtualCameraSourceProvider.notifier).select((
      deviceId: other.id,
      front: false,
    ));
    expect((await menu.items()).last.label, 'SM F9710 · 前置镜头');
    status['front'] = false;
    final items = await menu.items();
    expect(items.last.label, 'SM F9710 · 后置镜头');
    await click(items.last.submenu!.items!.first);
    expect(configurations(), isEmpty);
    await click(items.first);
    expect(configurations().single.arguments, {'enabled': false});
    expect((await menu.items()).last.label, 'Pixel · 后置镜头');
  });

  test('断线不会误开另一台设备，正在共享时即使扩展异常或离线也能停止', () async {
    final initial = await menu.items();
    phones = {other.id: other};
    container.invalidate(cameraPhonesProvider);
    await click(initial.first);
    expect(configurations(), isEmpty);
    phones = {};
    container.invalidate(cameraPhonesProvider);
    status.addAll({
      'enabled': true,
      'deviceId': phone.id,
      'front': true,
      'installed': false,
    });
    final active = await menu.items();
    expect(active.last.label, 'R5GL123456 · 前置镜头 · 已离线');
    await click(active.first);
    expect(configurations().single.arguments, {'enabled': false});
    final empty = await menu.items();
    expect(empty.first.disabled, isTrue);
    expect(empty.last.label, '请连接一台 Android 设备');
  });

  test('原生先停止时点击旧的切镜头项不会重新开启共享', () async {
    status.addAll({'enabled': true, 'deviceId': phone.id});
    final items = await menu.items();
    status['enabled'] = false;
    await click(items.last.submenu!.items!.last);
    expect(configurations(), isEmpty);
  });

  test('需要签名或 Android 版本过低时禁用开启，英文菜单展示原因', () async {
    const en = AppLocalizations(Locale('en'));
    final english = VirtualCameraTrayMenu(container, en);
    status['hostCanShare'] = false;
    var items = await english.items();
    expect(items.first.disabled, isTrue);
    expect(items.first.toolTip, en.t('virtualCameraHostSigningRequired'));
    expect(items.last.label, 'SM F9710 · Back camera');
    status['hostCanShare'] = true;
    phones = {'old': const DiscoveredDevice(id: 'old', status: 'device')};
    container.invalidate(cameraPhonesProvider);
    items = await english.items();
    expect(items.first.disabled, isTrue);
    expect(items.first.toolTip, en.t('virtualCameraSdk'));
    expect(items.last.submenu!.items!.every((e) => e.disabled), isTrue);
    expect(configurations(), isEmpty);
  });

  test('同型号手机用连接标识末尾区分', () {
    phones[other.id] = const DiscoveredDevice(
      id: 'usb-987654',
      status: 'device',
      model: 'SM_F9710',
    );
    expect(cameraPhoneName(phones, phone.id), 'SM F9710 · 123456');
    expect(cameraPhoneName(phones, other.id), 'SM F9710 · 987654');
  });

  test('打开菜单等待已经在途的设置查询，只读一次原生状态', () async {
    reading = Completer<void>();
    container.listen(virtualCameraProvider, (_, _) {});
    await container.pump();
    final result = menu.items();
    await container.pump();
    status.addAll({'enabled': true, 'deviceId': phone.id, 'front': true});
    reading!.complete();
    expect((await result).last.label, 'SM F9710 · 前置镜头');
    expect(calls.map((call) => call.method), ['status']);
  });

  test('macOS 主托盘左右键都刷新摄像头，子菜单和开关通过实际菜单 ID 派发', () async {
    const tray = MethodChannel('tray_manager');
    const window = MethodChannel('window_manager');
    const screen = MethodChannel('dev.leanflutter.plugins/screen_retriever');
    final platform = ShortcutPlatformMocks()..setUp();
    addTearDown(() {
      DesktopWindowManagerService.dispose();
      messenger.setMockMethodCallHandler(screen, null);
      platform.tearDown();
    });
    messenger.setMockMethodCallHandler(window, (call) async {
      if (call.method == 'getBounds') {
        return {'x': 0.0, 'y': 0.0, 'width': 1100.0, 'height': 780.0};
      }
      return call.method.startsWith('is') ? false : null;
    });
    messenger.setMockMethodCallHandler(screen, (call) async {
      const origin = {'dx': 0.0, 'dy': 0.0};
      const display = {
        'id': '1',
        'size': {'width': 1600.0, 'height': 900.0},
        'visiblePosition': origin,
      };
      return switch (call.method) {
        'getAllDisplays' => {
          'displays': [display],
        },
        'getCursorScreenPoint' => origin,
        _ => display,
      };
    });
    await DesktopWindowManagerService.initialize();
    DesktopWindowManagerService.setProviderContainer(container);

    final setIconIndex = platform.trayCalls.indexWhere(
      (call) => call.method == 'setIcon',
    );
    final setToolTipIndex = platform.trayCalls.indexWhere(
      (call) => call.method == 'setToolTip',
    );
    expect(setIconIndex, greaterThanOrEqualTo(0));
    expect(setToolTipIndex, greaterThan(setIconIndex));
    expect(platform.trayCalls[setToolTipIndex].arguments, {
      'toolTip': 'AnyDeck',
    });

    Future<void> send(String event, [int? id]) async {
      await messenger.handlePlatformMessage(
        tray.name,
        tray.codec.encodeMethodCall(
          MethodCall(event, id == null ? null : {'id': id}),
        ),
        null,
      );
      await Future<void>.delayed(Duration.zero);
      await container.pump();
    }

    Map item(String key) {
      final update = platform.trayCalls.lastWhere(
        (call) => call.method == 'setContextMenu',
      );
      final entries = update.arguments['menu']['items'] as List;
      return entries.singleWhere((entry) => entry['key'] == key) as Map;
    }

    await send('onTrayIconMouseDown');
    expect(platform.trayCalls.last.method, 'popUpContextMenu');
    expect(item('camera_source')['label'], 'SM F9710 · 后置镜头');
    final lenses = item('camera_source')['submenu']['items'] as List;
    await send('onTrayMenuItemClick', lenses.last['id'] as int);
    await send('onTrayIconRightMouseDown');
    expect(item('camera_source')['label'], 'SM F9710 · 前置镜头');
    await send('onTrayMenuItemClick', item('toggle_camera')['id'] as int);
    expect(configurations().single.arguments['front'], isTrue);
    await send('onTrayIconMouseDown');
    expect(item('toggle_camera')['label'], '关闭摄像头共享');
    expect(item('toggle_mcp')['label'], '启动 MCP 服务');
    expect(item('exit_app')['label'], contains('退出'));
  }, skip: !Platform.isMacOS);

  test('托盘初始化在设置图标后配置正确的软件名称提示', () async {
    const window = MethodChannel('window_manager');
    const screen = MethodChannel('dev.leanflutter.plugins/screen_retriever');
    final platform = ShortcutPlatformMocks()..setUp();
    addTearDown(() {
      DesktopWindowManagerService.dispose();
      messenger.setMockMethodCallHandler(screen, null);
      platform.tearDown();
    });
    messenger.setMockMethodCallHandler(window, (call) async {
      if (call.method == 'getBounds') {
        return {'x': 0.0, 'y': 0.0, 'width': 1100.0, 'height': 780.0};
      }
      return call.method.startsWith('is') ? false : null;
    });
    messenger.setMockMethodCallHandler(screen, (call) async {
      const origin = {'dx': 0.0, 'dy': 0.0};
      const display = {
        'id': '1',
        'size': {'width': 1600.0, 'height': 900.0},
        'visiblePosition': origin,
      };
      return switch (call.method) {
        'getAllDisplays' => {
          'displays': [display],
        },
        'getCursorScreenPoint' => origin,
        _ => display,
      };
    });

    await DesktopWindowManagerService.initialize();

    final setIconIndex = platform.trayCalls.indexWhere(
      (call) => call.method == 'setIcon',
    );
    final setToolTipIndex = platform.trayCalls.indexWhere(
      (call) => call.method == 'setToolTip',
    );
    expect(setIconIndex, greaterThanOrEqualTo(0));
    expect(setToolTipIndex, greaterThan(setIconIndex));
    expect(platform.trayCalls[setToolTipIndex].arguments, {
      'toolTip': 'AnyDeck',
    });
  }, skip: !(Platform.isWindows || Platform.isMacOS));
}
