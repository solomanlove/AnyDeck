import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:any_deck/app/settings/app_settings.dart';
import 'package:any_deck/app/settings/app_settings_controller.dart';
import 'package:any_deck/app/widget/app_toast.dart';
import 'package:any_deck/app/window/mirror/mirror_toolbar_button.dart';
import 'package:any_deck/app/window/mirror/mirror_window_app.dart';
import 'package:any_deck/core/apps/adb_package.dart';
import 'package:any_deck/core/device_info/device_overview.dart';
import 'package:any_deck/core/logging/app_log_recorder.dart';
import 'package:any_deck/core/process/host_platform_service.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/core/scrcpy/embedded_scrcpy_service.dart';
import 'package:any_deck/core/scrcpy/mirror_stream_health.dart';
import 'package:any_deck/core/scrcpy/mirror_transport_devices_provider.dart';
import 'package:any_deck/core/scrcpy/scrcpy_keycode_helper.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/mirror_transport_fakes.dart';
import 'support/shortcut_test_fixture.dart';

const _shared = '127.0.0.1:5559';

/// 保留真实窗口和投屏 Notifier，只替换设备、原生窗口及视频像素边界。
class _WindowMirrors extends TransportMirrors {
  final controls = <Uint8List>[];

  @override
  Future<bool> sendControl({
    required String deviceId,
    required Uint8List controlMessage,
  }) async {
    expect(deviceId, _shared);
    controls.add(controlMessage);
    return true;
  }

  @override
  Map<String, int>? getVideoSize(String deviceId) =>
      isActive(deviceId) ? const {'width': 1920, 'height': 1448} : null;

  @override
  int? getDecodedFrames(String deviceId) => isActive(deviceId) ? 30 : null;

  @override
  int? getVirtualDisplayId(String deviceId) => null;
}

/// 记录截图目标，避免触发真实 ADB。
class _WindowAdb extends TransportAdb {
  final captures = <String>[];

  @override
  Future<Uint8List> captureScreenshot(
    String deviceId, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    captures.add(deviceId);
    return Uint8List.fromList([1, 2, 3]);
  }
}

/// 保留复制结果，避免改写系统剪贴板。
class _WindowHost extends Fake implements HostPlatformService {
  final copies = <Uint8List>[];

  @override
  Future<bool> copyImageToClipboard(Uint8List bytes) async {
    copies.add(bytes);
    return true;
  }
}

/// 只更新测试屏幕状态，不启动物理设备的 getevent 监听。
class _WindowPower extends ScreenPowerOffNotifier {
  _WindowPower() : super(_shared);

  @override
  Future<void> toggleScreenPower(bool off) async => state = off;
}

/// 避免异步加载真实用户设置，固定测试窗口工具栏的展示方式。
class _Settings extends AppSettingsController {
  @override
  AppSettings build() => AppSettings(mirrorControlsAlwaysVisible: true);
}

/// 不读取真实设备历史，平台与在线状态由会话边界提供。
class _Registry extends DeviceRegistryNotifier {
  @override
  List<RegisteredDevice> build() => const [];
}

/// 保留窗口对应用列表的真实订阅，隔离磁盘与手机查询。
class _Packages extends PackagesNotifier {
  _Packages(super.deviceId);
  @override
  AsyncValue<List<AdbPackage>> build() => const AsyncData([]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const windows = MethodChannel('mixin.one/desktop_multi_window');
  const channels = MethodChannel('mixin.one/desktop_multi_window/channels');
  const windowManager = MethodChannel('window_manager');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late _WindowMirrors mirrors;
  late _WindowAdb adb;
  late _WindowHost host;
  late ProviderContainer container;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(windows, (call) async {
      if (call.method == 'getAllWindows') return <Object>[];
      if (call.method == 'getWindowDefinition') {
        return {'windowId': 'shared-mirror-test', 'windowArgument': ''};
      }
      return null;
    });
    messenger.setMockMethodCallHandler(channels, (call) async => true);
    messenger.setMockMethodCallHandler(windowManager, (call) async {
      if (call.method == 'getSize') return {'width': 800.0, 'height': 600.0};
      if (call.method == 'getPosition') return {'x': 0.0, 'y': 0.0};
      if (call.method.startsWith('is')) return false;
      return null;
    });
    mirrors = _WindowMirrors();
    adb = _WindowAdb()..serials[_shared] = '';
    host = _WindowHost();
    container = ProviderContainer(
      overrides: [
        windowIdProvider.overrideWithValue('shared-mirror-test'),
        appSettingsProvider.overrideWith(_Settings.new),
        adbServiceProvider.overrideWithValue(adb),
        hostPlatformServiceProvider.overrideWithValue(host),
        screenPowerOffProvider(_shared).overrideWith(_WindowPower.new),
        embeddedScrcpyServiceProvider.overrideWithValue(mirrors),
        deviceRegistryProvider.overrideWith(_Registry.new),
        deviceSdkVersionProvider.overrideWith((ref, deviceId) => 34),
        packagesProvider(_shared).overrideWith(() => _Packages(_shared)),
        deviceOverviewProvider.overrideWith(
          (ref, deviceId) =>
              Stream.value(DeviceOverview.fromJson({'name': 'Test phone'})),
        ),
        mirrorTransportDevicesProvider.overrideWith(
          (ref) => const Stream.empty(),
        ),
      ],
    );
  });

  tearDown(() {
    container.dispose();
    messenger.setMockMethodCallHandler(windows, null);
    messenger.setMockMethodCallHandler(channels, null);
    messenger.setMockMethodCallHandler(windowManager, null);
  });

  Future<void> openWindow(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MirrorWindowApp(
          windowId: 'shared-mirror-test',
          argument: {'deviceId': _shared, 'deviceName': 'Test phone'},
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(mirrors.starts, hasLength(1));
    expect(container.read(deviceOnlineProvider(_shared)), isTrue);
    mirrors.qualities[_shared] = const MirrorVideoQuality(
      maxSize: 1920,
      bitrate: 16000000,
    );
  }

  Future<void> congest(WidgetTester tester) async {
    mirrors.health[_shared] = const MirrorStreamHealth(videoLagMs: 500);
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pump();
  }

  testWidgets('点击投屏画面后可快捷息屏和截图，打开弹窗时暂停', (tester) async {
    await openWindow(tester);
    addTearDown(AppToast.dismiss);
    await tester.pump(const Duration(milliseconds: 200));
    // 走真实画面的鼠标事件，点击手机输入框后仍须保留电脑输入法连接。
    await tester.tap(find.byType(Texture), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(tester.testTextInput.hasAnyClients, isTrue);
    final modifiers = [
      defaultTargetPlatform == TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.altLeft,
    ];
    Future<void> press(LogicalKeyboardKey key) =>
        pressShortcut(tester, key, modifiers: modifiers);

    await press(LogicalKeyboardKey.keyS);
    expect(adb.captures, [_shared]);
    expect(host.copies, [
      [1, 2, 3],
    ]);
    await press(LogicalKeyboardKey.keyO);
    expect(container.read(screenPowerOffProvider(_shared)), isTrue);

    // 即使弹窗没有请求焦点，后台的投屏页面也不能响应。
    final context = tester.element(find.byType(Texture));
    final dialog = showDialog<void>(
      context: context,
      requestFocus: false,
      builder: (_) => const AlertDialog(content: Text('modal')),
    );
    await tester.pump();
    mirrors.controls.clear();
    tester.testTextInput.enterText('弹窗期间不转发');
    await tester.pump();
    await press(LogicalKeyboardKey.keyO);
    expect(container.read(screenPowerOffProvider(_shared)), isTrue);
    expect(mirrors.controls, isEmpty);
    Navigator.of(context).pop();
    await dialog;
    await tester.pump();
    // 主动释放输入焦点后仍由祖先 FocusScope 处理窗口快捷键。
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, isA<FocusScopeNode>());
    await press(LogicalKeyboardKey.keyO);
    expect(container.read(screenPowerOffProvider(_shared)), isFalse);
  }, variant: TargetPlatformVariant.desktop());

  testWidgets('投屏选词期间不发拼音，确认后只发一次整段中文，英文与退格仍可用', (tester) async {
    await openWindow(tester);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byType(Texture), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(tester.testTextInput.hasAnyClients, isTrue);
    expect(mirrors.controls.map((bytes) => bytes.first), [2, 2]);
    mirrors.controls.clear();
    for (final pinyin in ['ni', 'nihao']) {
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: pinyin,
          selection: TextSelection.collapsed(offset: pinyin.length),
          composing: TextRange(start: 0, end: pinyin.length),
        ),
      );
      await tester.pump();
    }
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    expect(mirrors.controls, isEmpty);
    tester.testTextInput.enterText('你好，AnyDeck🙂');
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    expect(mirrors.controls, [
      ScrcpyKeycodeHelper.serializeSetClipboard('你好，AnyDeck🙂', paste: true),
    ]);
    expect(tester.testTextInput.editingState?['text'], isEmpty);
    mirrors.controls.clear();
    tester.testTextInput.enterText('Abc 123');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    expect(mirrors.controls, [
      ScrcpyKeycodeHelper.serializeTextEvent('Abc 123'),
      for (final action in [0, 1])
        ScrcpyKeycodeHelper.serializeKeyCodeEvent(
          action: action,
          keycode: 67,
          repeat: 0,
          metaState: 0,
        ),
    ]);
  }, variant: TargetPlatformVariant.desktop());

  testWidgets('工具栏切换输入法同步无需重新投屏，关闭后保留物理按键与手动粘贴', (tester) async {
    await openWindow(tester);
    await tester.pump(const Duration(milliseconds: 200));
    final texture = tester.widget<Texture>(find.byType(Texture));
    await tester.tap(
      find.byIcon(MirrorToolIcons.keyboard),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(container.read(appSettingsProvider).mirrorInputSync, isFalse);
    expect(find.byIcon(MirrorToolIcons.keyboardOff), findsOneWidget);
    await tester.tap(find.byType(Texture), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(tester.testTextInput.hasAnyClients, isFalse);
    mirrors.controls.clear();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA, character: 'a');
    expect(mirrors.controls, [
      for (final action in [0, 1])
        ScrcpyKeycodeHelper.serializeKeyCodeEvent(
          action: action,
          keycode: 29,
          repeat: 0,
          metaState: 0,
        ),
    ]);
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      return call.method == 'Clipboard.getData' ? {'text': '手动粘贴'} : null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final modifier = defaultTargetPlatform == TargetPlatform.macOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    await pressShortcut(tester, LogicalKeyboardKey.keyV, modifiers: [modifier]);
    await tester.tap(find.byIcon(MirrorToolIcons.type));
    await tester.pump();
    final paste = ScrcpyKeycodeHelper.serializeSetClipboard(
      '手动粘贴',
      paste: true,
    );
    expect(mirrors.controls.where((b) => b[0] == 9), [paste, paste]);
    await tester.tap(
      find.byIcon(MirrorToolIcons.keyboardOff),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(container.read(appSettingsProvider).mirrorInputSync, isTrue);
    await tester.tap(find.byType(Texture), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(tester.testTextInput.hasAnyClients, isTrue);
    mirrors.controls.clear();
    tester.testTextInput.enterText('恢复中文');
    await tester.pump();
    expect(mirrors.controls, [
      ScrcpyKeycodeHelper.serializeSetClipboard('恢复中文', paste: true),
    ]);
    expect(mirrors.starts, hasLength(1));
    expect(
      tester.widget<Texture>(find.byType(Texture)).textureId,
      texture.textureId,
    );
  }, variant: TargetPlatformVariant.desktop());

  testWidgets('投屏粘贴快捷键和 T 按钮均完整粘贴电脑剪贴板中的中文', (tester) async {
    await openWindow(tester);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byType(Texture), kind: PointerDeviceKind.mouse);
    await tester.pump();
    const text = '中文 A\n第二行';
    var reads = 0;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        reads++;
        return {'text': text};
      }
      expect(call.method, isNot('Clipboard.setData'));
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final modifier = defaultTargetPlatform == TargetPlatform.macOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    await pressShortcut(tester, LogicalKeyboardKey.keyV, modifiers: [modifier]);
    await tester.tap(find.byIcon(MirrorToolIcons.type));
    await tester.pump();
    expect(reads, 2);
    final paste = ScrcpyKeycodeHelper.serializeSetClipboard(text, paste: true);
    expect(mirrors.controls.where((b) => b[0] == 9 || b[0] == 1), [
      paste,
      paste,
    ]);
  }, variant: TargetPlatformVariant.desktop());

  testWidgets('开启白板时丢弃未确认的拼音并暂停粘贴，退出后点击手机继续输入', (tester) async {
    await openWindow(tester);
    await tester.pump(const Duration(milliseconds: 200));
    final toggle = find.byKey(const ValueKey('mirror-whiteboard-toggle'));
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'ce',
        composing: TextRange(start: 0, end: 2),
        selection: TextSelection.collapsed(offset: 2),
      ),
    );
    await tester.pump();
    await tester.tap(toggle, kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(tester.testTextInput.hasAnyClients, isFalse);
    var reads = 0;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') reads++;
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.tap(find.byIcon(MirrorToolIcons.type));
    await tester.pump();
    expect(reads, 0);
    expect(mirrors.controls, isEmpty);
    await tester.tap(toggle, kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.tap(find.byType(Texture), kind: PointerDeviceKind.mouse);
    await tester.pump();
    tester.testTextInput.enterText('测试');
    await tester.pump();
    expect(
      mirrors.controls.last,
      ScrcpyKeycodeHelper.serializeSetClipboard('测试', paste: true),
    );
  });

  testWidgets('共享手机在真实投屏窗口拥塞降档后恢复，关闭窗口释放新会话', (tester) async {
    await openWindow(tester);
    final logOffset = AppLogRecorder.instance.history.length;
    final gate = Completer<void>();
    mirrors.stopGates[_shared] = gate;
    // 原生 Texture/Server 清理会异步完成，必须让窗口观察到中间的空 Session。
    await congest(tester);
    gate.complete();
    await tester.pump();
    await tester.pump();

    expect(mirrors.starts, hasLength(2));
    expect(mirrors.requestedQualities.last?.maxSize, 1280);
    expect(mirrors.requestedQualities.last?.bitrate, 4000000);
    expect(container.read(activeEmbeddedMirrorProvider(_shared)), isNotNull);
    expect(container.read(deviceOnlineProvider(_shared)), isTrue);
    expect(container.read(mirrorDisconnectedProvider(_shared)), 0);
    expect(
      AppLogRecorder.instance.history.skip(logOffset),
      contains(
        allOf(
          contains('mirror: stream_recovery_requested'),
          contains('video_lag_ms=500'),
          contains('bitrate=4000000'),
        ),
      ),
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(mirrors.isActive(_shared), isFalse);
    expect(mirrors.events.last, 'stopped:$_shared');
  });

  testWidgets('真实投屏窗口在降档清理期间关闭，不重新启动已关闭的会话', (tester) async {
    await openWindow(tester);
    final gate = Completer<void>();
    mirrors.stopGates[_shared] = gate;
    await congest(tester);
    expect(mirrors.events, contains('stop:$_shared'));

    await tester.pumpWidget(const SizedBox.shrink());
    gate.complete();
    await tester.pump();
    await tester.pump();

    expect(mirrors.starts, hasLength(1));
    expect(mirrors.isActive(_shared), isFalse);
    expect(container.read(activeEmbeddedMirrorProvider(_shared)), isNull);
    expect(container.read(mirrorDisconnectedProvider(_shared)), 0);
    expect(tester.takeException(), isNull);
  });
}
