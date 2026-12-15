import 'dart:async';

import 'package:any_deck/app/widget/compact_switch.dart';
import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/window/virtual_camera_tray_menu.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/core/scrcpy/device_capture_compatibility.dart';
import 'package:any_deck/core/scrcpy/embedded_camera_backend.dart';
import 'package:any_deck/core/virtual_camera/virtual_camera_controller.dart';
import 'package:any_deck/features/control/controller/virtual_camera_source.dart';
import 'package:any_deck/features/control/widgets/virtual_camera_controls.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 私下预览可延迟归还镜头，验证切换时共享端确实等到了释放。
class _PrivateCamera implements CameraBackend {
  _PrivateCamera(this.id);
  final int id;
  final _exit = Completer<int>();
  Completer<void>? release;
  bool stopped = false;
  @override
  Future<int> start() async => id;
  @override
  Future<int> get exited => _exit.future;
  @override
  Future<Map<String, int>?> videoSize() async => {'width': 1280, 'height': 720};
  @override
  void cancel() {}
  @override
  Future<void> stop() async {
    await release?.future;
    stopped = true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('anydeck/virtual_camera');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final preview = find.byKey(const ValueKey('settings-camera-preview-toggle'));
  final share = find.byKey(const ValueKey('virtual-camera-enable'));
  late List<MethodCall> calls;
  late List<bool> lenses;
  late List<_PrivateCamera> cameras;
  late bool sharing, signed, front;
  Completer<Object?>? pending;
  const output = {'textureId': 95, 'width': 1280, 'height': 720};

  List<MethodCall> named(String name) =>
      calls.where((call) => call.method == name).toList();

  setUp(() {
    calls = [];
    lenses = [];
    cameras = [];
    sharing = false;
    signed = true;
    front = false;
    pending = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'rotateOutput') return null;
      if (call.method == 'openOutputPreview') {
        return pending == null ? output : pending!.future;
      }
      if (call.method == 'closeOutputPreview') return null;
      if (call.method == 'configure') {
        sharing = call.arguments['enabled'] as bool;
        front = call.arguments['front'] == true;
      }
      return {
        'supported': true,
        'activation': signed ? 'ready' : 'notInstalled',
        'installed': signed,
        'hostCanShare': signed,
        'enabled': sharing,
        'deviceId': sharing ? 'phone' : '',
        'front': front,
      };
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<void> mount(WidgetTester tester, {bool online = true}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          virtualCameraHostProvider.overrideWithValue(true),
          cameraPhonesProvider.overrideWith(
            (_) => {
              if (online)
                'phone': const DiscoveredDevice(
                  id: 'phone',
                  status: 'device',
                  model: 'Pixel',
                ),
            },
          ),
          deviceSdkVersionProvider('phone').overrideWith((_) => 36),
          deviceOnlineProvider('phone').overrideWith((_) => online),
          captureSdkProvider('phone').overrideWith((_) async => 36),
          virtualCameraPathsProvider.overrideWith(
            (_) async => {'adbPath': '/adb', 'jarPath': '/server'},
          ),
          cameraBackendFactoryProvider.overrideWithValue(
            (_, _) => throw StateError('设置不应启动普通纹理'),
          ),
          privateCameraBackendFactoryProvider.overrideWithValue((_, front) {
            lenses.add(front);
            final camera = _PrivateCamera(70 + cameras.length);
            cameras.add(camera);
            return camera;
          }),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizationsDelegate(),
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: const Scaffold(
            body: SingleChildScrollView(
              child: VirtualCameraControls(deviceId: 'phone'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> leave(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  // 检查纹理的实际坐标，额外镜像、旋转或单边缩放都会被发现。
  void expectFrame(WidgetTester tester, int id) {
    final texture = find.byType(Texture);
    expect(tester.widget<Texture>(texture).textureId, id);
    final box = tester.renderObject<RenderBox>(texture);
    expect(box.size.aspectRatio, closeTo(16 / 9, 0.001));
    final origin = box.localToGlobal(Offset.zero);
    expect(
      box.localToGlobal(Offset(box.size.width, 0)),
      origin + Offset(box.size.width, 0),
    );
    expect(
      box.localToGlobal(Offset(0, box.size.height)),
      origin + Offset(0, box.size.height),
    );
  }

  testWidgets('共享前可私下取景和切镜头，未安装扩展也不会向系统送帧', (tester) async {
    signed = false;
    await mount(tester);
    expect(cameras, isEmpty);
    expect(find.byType(Texture), findsNothing);
    await tap(tester, preview);
    expectFrame(tester, 70);
    expect(lenses, [false]);
    await tap(tester, find.text('前置镜头'));
    expect(cameras.first.stopped, true);
    expect(lenses, [false, true]);
    expectFrame(tester, 71);
    await leave(tester);
    expect(cameras.last.stopped, true);
    expect(calls.where((call) => call.method != 'status'), isEmpty);
  });

  testWidgets('私下旋转当前前置镜头，保持同一纹理且不打开系统摄像头', (tester) async {
    signed = false;
    await mount(tester);
    final left = find.text('左转 90°');
    expect(left, findsNothing);
    await tap(tester, find.text('前置镜头'));
    await tap(tester, preview);
    await tap(tester, left);
    await tap(tester, left);
    expect(named('rotateOutput').map((call) => call.arguments), [
      {'deviceId': 'phone', 'front': true, 'clockwise': false},
      {'deviceId': 'phone', 'front': true, 'clockwise': false},
    ]);
    expect(lenses, [true]);
    expect(cameras.single.stopped, false);
    expectFrame(tester, 70);
    expect(named('configure'), isEmpty);
    expect(named('openOutputPreview'), isEmpty);
    await leave(tester);
  });

  testWidgets('共享时旋转后置画面，继续读取同一个系统输出', (tester) async {
    sharing = true;
    await mount(tester);
    await tap(tester, preview);
    await tap(tester, find.text('右转 90°'));
    expect(named('rotateOutput').single.arguments, {
      'deviceId': 'phone',
      'front': false,
      'clockwise': true,
    });
    expectFrame(tester, 95);
    expect(named('openOutputPreview'), hasLength(1));
    expect(named('closeOutputPreview'), isEmpty);
    expect(named('configure'), isEmpty);
    expect(cameras, isEmpty);
    await leave(tester);
  });

  testWidgets('已共享时只打开系统读端，退出设置后继续共享', (tester) async {
    sharing = true;
    await mount(tester);
    expect(named('openOutputPreview'), isEmpty);
    await tap(tester, preview);
    expectFrame(tester, 95);
    expect(cameras, isEmpty);
    final opened = named('openOutputPreview').single.arguments;
    expect(opened['deviceId'], 'phone');
    await leave(tester);
    expect(
      named('closeOutputPreview').single.arguments['client'],
      opened['client'],
    );
    expect(named('configure'), isEmpty);
    expect(sharing, true);
  });

  testWidgets('共享等私下镜头释放后接管，停止共享不会重新开始私下采集', (tester) async {
    await mount(tester);
    await tap(tester, preview);
    final camera = cameras.single;
    camera.release = Completer<void>();
    tester.widget<CompactSwitchTile>(share).onChanged!(true);
    await tester.pump();
    expect(named('configure'), isEmpty);
    expect(named('openOutputPreview'), isEmpty);
    camera.release!.complete();
    await tester.pumpAndSettle();
    expect(camera.stopped, true);
    expect(named('configure').single.arguments['enabled'], true);
    expectFrame(tester, 95);
    await tap(tester, share);
    expect(named('closeOutputPreview'), hasLength(1));
    expect(find.byType(Texture), findsNothing);
    expect(cameras, hasLength(1));
    await leave(tester);
  });

  testWidgets('菜单沿用设置选中的前置镜头，等私下取景释放后共享，关闭时同步设置', (tester) async {
    await mount(tester);
    await tap(tester, find.text('前置镜头'));
    await tap(tester, preview);
    final camera = cameras.single;
    camera.release = Completer<void>();
    final context = tester.element(share);
    final menu = VirtualCameraTrayMenu(
      ProviderScope.containerOf(context),
      context.l10n,
    );
    final items = await menu.items();
    expect(items.last.label, 'Pixel · 前置镜头');
    items.first.onClick!(items.first);
    await tester.pump();
    expect(named('configure'), isEmpty);
    camera.release!.complete();
    await tester.pumpAndSettle();
    expect(camera.stopped, isTrue);
    expect(named('configure').single.arguments['front'], isTrue);
    expect(tester.widget<CompactSwitchTile>(share).value, isTrue);
    expectFrame(tester, 95);
    final stop = (await menu.items()).first;
    stop.onClick!(stop);
    await tester.pumpAndSettle();
    expect(tester.widget<CompactSwitchTile>(share).value, isFalse);
    expect(named('closeOutputPreview'), hasLength(1));
    expect(cameras, hasLength(1));
    await leave(tester);
  });

  testWidgets('关闭取景后迟到的读端不会恢复画面，再次打开时使用新的令牌', (tester) async {
    sharing = true;
    pending = Completer<Object?>();
    await mount(tester);
    await tap(tester, preview);
    final first = named('openOutputPreview').single.arguments['client'];
    await tap(tester, preview);
    expect(named('closeOutputPreview').single.arguments['client'], first);
    pending!.complete(output);
    pending = null;
    await tester.pumpAndSettle();
    expect(find.byType(Texture), findsNothing);
    await tap(tester, preview);
    expect(named('openOutputPreview').last.arguments['client'], isNot(first));
    expectFrame(tester, 95);
    await leave(tester);
  });

  testWidgets('没有在线来源时不能开始私下预览', (tester) async {
    await mount(tester, online: false);
    expect(tester.widget<OutlinedButton>(preview).onPressed, isNull);
    expect(cameras, isEmpty);
    expect(named('openOutputPreview'), isEmpty);
    await leave(tester);
  });

  testWidgets('系统读端首帧超时会释放租约，由用户重新打开取景', (tester) async {
    sharing = true;
    pending = Completer<Object?>();
    await mount(tester);
    await tap(tester, preview);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('无法读取预览画面，请关闭取景后重试。'), findsOneWidget);
    expect(named('closeOutputPreview'), hasLength(1));
    await tester.pump(const Duration(seconds: 2));
    expect(named('openOutputPreview'), hasLength(1));
    pending!.complete(output);
    pending = null;
    await tap(tester, preview);
    await tap(tester, preview);
    expectFrame(tester, 95);
    await leave(tester);
    expect(named('closeOutputPreview'), hasLength(2));
    expect(named('configure'), isEmpty);
  });

  testWidgets('另一窗口停止共享时显示真实原因，等待状态刷新期间也不会私下采集', (tester) async {
    sharing = true;
    pending = Completer<Object?>();
    await mount(tester);
    await tap(tester, preview);
    pending!.completeError(
      PlatformException(code: 'virtualCameraPreviewShareRequired'),
    );
    await tester.pumpAndSettle();
    expect(find.text('该设备的系统摄像头共享已关闭。'), findsOneWidget);
    expect(named('closeOutputPreview'), hasLength(1));
    expect(cameras, isEmpty);
    await leave(tester);
  });

  testWidgets('隐藏窗口会停止私下取景，返回窗口后等待手动开启', (tester) async {
    await mount(tester);
    await tap(tester, preview);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(cameras.single.stopped, true);
    expect(find.byType(Texture), findsNothing);
    expect(named('configure'), isEmpty);
    await leave(tester);
  });
}
