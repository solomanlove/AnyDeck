import 'package:any_deck/app/window/mirror/mirror_window_controller.dart';
import 'package:any_deck/app/window/multi_window_compat.dart';
import 'package:any_deck/core/ios/ios_mirror_service.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mirror_transport_fakes.dart';

/// 保留控制器的真实缩放事件，隔离 USB、WDA 和本地设备记录。
class _UsbMirror extends ActiveIosMirrorNotifier {
  _UsbMirror() : super('iphone');

  @override
  int build() => 1;

  @override
  Future<void> forceStop() async {}
}

class _Registry extends DeviceRegistryNotifier {
  @override
  List<RegisteredDevice> build() => const [];
}

void main() {
  testWidgets('iOS 最大化还原和缩小后继续按 USB 帧比例贴合并锁定窗口', (tester) async {
    const native = MethodChannel('any_deck/window');
    const manager = MethodChannel('window_manager');
    final messenger = tester.binding.defaultBinaryMessenger;
    final adb = TransportAdb();
    final key = GlobalKey();
    late WidgetRef widgetRef;
    var frame = const Size(437, 750);
    var lockedRatio = 0.0;
    var maximized = false;

    // 模拟原生窗口写入和回读，覆盖 macOS 与 window_manager 降级路径。
    Future<Object?> handle(MethodCall call) async {
      final args = call.arguments;
      switch (call.method) {
        case 'isMaximized':
          return maximized;
        case 'getWindowFrame':
        case 'getBounds':
          return {
            'left': 0.0,
            'top': 0.0,
            'x': 0.0,
            'y': 0.0,
            'width': frame.width,
            'height': frame.height,
          };
        case 'setWindowFrame':
        case 'setBounds':
          frame = Size(args['width'], args['height']);
        case 'setAspectRatio':
          lockedRatio = args['aspectRatio'];
      }
      return null;
    }

    messenger.setMockMethodCallHandler(native, handle);
    messenger.setMockMethodCallHandler(manager, handle);
    addTearDown(() {
      messenger.setMockMethodCallHandler(native, null);
      messenger.setMockMethodCallHandler(manager, null);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeIosMirrorProvider('iphone').overrideWith(_UsbMirror.new),
          deviceOverviewProvider('iphone')
              .overrideWith((_) => const Stream.empty()),
          deviceRegistryProvider.overrideWith(_Registry.new),
          adbServiceProvider.overrideWithValue(adb),
        ],
        child: Consumer(
          builder: (context, ref, child) {
            widgetRef = ref;
            return SizedBox.expand(key: key);
          },
        ),
      ),
    );
    final controller = MirrorWindowController(
      ref: widgetRef,
      deviceId: 'iphone',
      windowId: 'usb',
      isIos: true,
    )..init(key, autoStartMirroring: false, initialAlwaysOnTop: false);
    addTearDown(controller.disposeController);
    addTearDown(() => tester.binding.setSurfaceSize(null));

    Future<void> layout(Size size) async {
      frame = size;
      await tester.binding.setSurfaceSize(
        Size(
          size.width - mirrorWindowSideChromeWidth,
          size.height - mirrorWindowTopChromeHeight,
        ),
      );
      await tester.pump();
    }

    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 30));
    }

    const aspect = 1180 / 2556;
    void expectFitted([double expected = aspect]) {
      final width = frame.width - mirrorWindowSideChromeWidth;
      final height = frame.height - mirrorWindowTopChromeHeight;
      expect(width / height, closeTo(expected, 0.001));
      expect(lockedRatio, closeTo(frame.aspectRatio, 0.001));
    }

    await layout(frame);
    controller.onWindowResized();
    await settle();
    expect(frame, const Size(437, 750));
    expect(lockedRatio, 0);

    controller.onWindowMaximize();
    controller.onIosVideoGeometryChanged(
      1180,
      2556,
      tester.getSize(find.byKey(key)),
    );
    await settle();
    expect(lockedRatio, 0);
    controller.onWindowUnmaximize();
    await settle();
    expectFitted();

    // macOS 可能只派发 maximize 和 resized，缩小后缺少 unmaximize。
    maximized = true;
    controller.onWindowMaximize();
    await layout(const Size(466, 959));
    controller.onWindowResized();
    await settle();
    expect(lockedRatio, 0);
    expect(frame, const Size(466, 959));

    maximized = false;
    await layout(const Size(390, 700));
    controller.onWindowResized();
    await settle();
    expectFitted();

    // 原生窗口限制最小宽度为 320，不能仅缩宽后让系统单独截断宽度。
    await layout(const Size(320, 530));
    controller.onWindowResized();
    await settle();
    expect(frame.width, greaterThanOrEqualTo(320));
    expectFitted();

    // 全屏期间旋转手机，退出后使用新的横屏比例，同时满足最小高度。
    controller.onWindowEnterFullScreen();
    controller.onIosVideoGeometryChanged(
      2556,
      1180,
      tester.getSize(find.byKey(key)),
    );
    await settle();
    expect(lockedRatio, 0);
    await layout(const Size(750, 460));
    controller.onWindowLeaveFullScreen();
    await settle();
    expect(frame.height, greaterThanOrEqualTo(420));
    expectFitted(1 / aspect);
    expect(adb.calls, isEmpty);
  });
}
