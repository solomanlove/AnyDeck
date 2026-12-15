import 'dart:async';

import 'package:any_deck/core/foldable/foldable_screen_controller.dart';
import 'package:any_deck/core/foldable/foldable_screen_service.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/core/scrcpy/embedded_scrcpy_service.dart';
import 'package:any_deck/core/scrcpy/screen_record_provider.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_adb_service.dart';

/// 两个测试窗口读取同一设备的状态，但只有执行请求的服务持有 Helper。
class _Device {
  FoldableScreen? manual;
  final selections = <String>[];
  final resets = <String>[];
  Completer<void>? pending;
}

class _Service extends FoldableScreenService {
  _Service(this.device, String id) : super(FakeAdbService(), id);

  final _Device device;
  @override
  bool hasSession = false;
  @override
  bool get ownsOverride => hasSession && device.manual != null;

  FoldableScreenSnapshot get snapshot => FoldableScreenSnapshot(
    capability: const FoldableScreenCapability(
      innerStateId: 1,
      outerStateId: 4,
      innerPhysicalId: '2001',
      outerPhysicalId: '2002',
    ),
    currentScreen: device.manual ?? FoldableScreen.outer,
    committedStateId: device.manual == FoldableScreen.inner ? 1 : 4,
    hasOverride: device.manual != null,
  );

  @override
  Future<FoldableScreenSnapshot> refresh({bool readDisplay = false}) async =>
      snapshot;

  @override
  Future<FoldableScreenSnapshot> select(FoldableScreen screen) async {
    device.selections.add(deviceId);
    hasSession = true;
    await device.pending?.future;
    device.manual = screen;
    return snapshot;
  }

  @override
  Future<FoldableScreenSnapshot> restoreAutomatic() async {
    device.resets.add(deviceId);
    device.manual = null;
    return snapshot;
  }
}

/// 只模拟投屏已就绪，保留实际的跨窗口处理与本地检查。
class _Mirror extends ActiveEmbeddedMirrorNotifier {
  _Mirror() : super('mirror');
  @override
  int? build() => 1;
}

class _Recording extends ScreenRecordNotifier {
  _Recording() : super('control');
  @override
  ScreenRecordState build() =>
      const ScreenRecordState(isRecording: true, durationSeconds: 1);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const platform = MethodChannel('mixin.one/desktop_multi_window/channels');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final control = controlFoldableScreenProvider('control');
  final mirror = foldableScreenProvider('mirror');
  late ProviderContainer scope;
  late _Device device;
  late Set<String> channels;
  late bool dropReply;

  setUp(() {
    device = _Device();
    channels = {};
    dropReply = false;
    // 同一测试引擎不能重复注册同名通道，使用两个不同的测试 ID 模拟两个 Engine。
    messenger.setMockMethodCallHandler(platform, (call) async {
      final data = call.arguments as Map;
      final channel = data['channel'] as String;
      if (call.method == 'registerMethodHandler') {
        expect(data['mode'], 'bidirectional');
        channels.add(channel);
        return null;
      }
      if (call.method == 'unregisterMethodHandler') {
        channels.remove(channel);
        return null;
      }
      final other = channels.where((name) => name != channel).firstOrNull;
      if (other == null) throw PlatformException(code: 'CHANNEL_UNREGISTERED');
      final reply = await messenger.handlePlatformMessage(
        platform.name,
        platform.codec.encodeMethodCall(
          MethodCall('methodCall', {...data, 'channel': other}),
        ),
        null,
      );
      if (dropReply) throw PlatformException(code: 'REPLY_LOST');
      return reply == null ? null : platform.codec.decodeEnvelope(reply);
    });
  });

  void open({bool recording = false}) {
    scope = ProviderContainer(
      overrides: [
        for (final id in ['control', 'mirror'])
          foldableScreenServiceProvider(id)
              .overrideWithValue(_Service(device, id)),
        deviceOnlineProvider('control').overrideWithValue(true),
        activeEmbeddedMirrorProvider('mirror').overrideWith(_Mirror.new),
        if (recording)
          screenRecordProvider('control').overrideWith(_Recording.new),
      ],
    );
    scope.read(selectedToolTabProvider.notifier).select(1);
    scope.listen(control, (_, _) {});
  }

  tearDown(() async {
    scope.dispose();
    await Future<void>.delayed(Duration.zero);
    messenger.setMockMethodCallHandler(platform, null);
    expect(channels, isEmpty);
  });

  test('已投屏时控制页委托投屏切屏，两个入口同步忙碌并复用同一 Helper', () async {
    open();
    scope.listen(mirror, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    expect(channels.length, 2);
    device.pending = Completer<void>();
    final change = scope.read(control.notifier).toggle();
    await Future<void>.delayed(Duration.zero);
    expect(scope.read(mirror).isBusy, isTrue);
    expect(scope.read(control).isBusy, isTrue);
    device.pending!.complete();
    expect(await change, isNull);
    expect(device.selections, ['mirror']);
    expect(scope.read(control).snapshot?.currentScreen, FoldableScreen.inner);
    expect(await scope.read(mirror.notifier).toggle(), isNull);
    await Future<void>.delayed(Duration.zero);
    expect(scope.read(control).isBusy, isFalse);
    expect(scope.read(control).snapshot?.currentScreen, FoldableScreen.outer);
    expect(device.selections, ['mirror', 'mirror']);
    expect(await scope.read(control.notifier).restoreAutomatic(), isNull);
    expect(device.resets, ['mirror']);
    expect(scope.read(control).snapshot?.hasOverride, isFalse);
  });

  test('先从控制页手动切屏再打开投屏，从投屏长按归还原会话', () async {
    open();
    await Future<void>.delayed(Duration.zero);
    expect(await scope.read(control.notifier).toggle(), isNull);
    expect(device.selections, ['control']);
    scope.listen(mirror, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    expect(await scope.read(mirror.notifier).restoreAutomatic(), isNull);
    expect(device.resets, ['control']);
    expect(await scope.read(mirror.notifier).toggle(), isNull);
    expect(device.selections, ['control', 'control']);
  });

  test('控制页录屏中拒绝投屏窗口的切屏请求', () async {
    open(recording: true);
    scope.listen(mirror, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    expect(
      await scope.read(mirror.notifier).toggle(),
      FoldableScreenError.recording,
    );
    expect(device.selections, isEmpty);
  });

  test('投屏已执行但回包丢失时控制页不重复切换', () async {
    open();
    scope.listen(mirror, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    dropReply = true;
    expect(
      await scope.read(control.notifier).toggle(),
      FoldableScreenError.failed,
    );
    expect(device.selections, ['mirror']);
    expect(scope.read(control).snapshot?.currentScreen, FoldableScreen.inner);
    expect(scope.read(control).isBusy, isFalse);
  });
}
