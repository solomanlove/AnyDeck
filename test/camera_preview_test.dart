import 'dart:async';
import 'dart:io';

import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/settings/app_settings.dart';
import 'package:any_deck/app/settings/app_settings_controller.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/core/scrcpy/embedded_camera_backend.dart';
import 'package:any_deck/core/scrcpy/device_capture_compatibility.dart';
import 'package:any_deck/features/apps/controller/camera_preview_controller.dart';
import 'package:any_deck/features/apps/widgets/camera_preview_view.dart';
import 'package:any_deck/features/control/widgets/camera_preview_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class PreviewBackendFake implements CameraBackend {
  PreviewBackendFake({
    this.textureId = 77,
    this.width = 1280,
    this.height = 720,
  });

  final int textureId;
  final int width;
  final int height;
  int starts = 0;
  int stops = 0;
  bool cancelled = false;
  Completer<int>? pending;
  final exit = Completer<int>();
  @override
  Future<int> start() async {
    starts++;
    return pending == null ? textureId : pending!.future;
  }

  @override
  Future<Map<String, int>?> videoSize() async => {
    'width': width,
    'height': height,
  };
  @override
  Future<int> get exited => exit.future;
  @override
  void cancel() {
    cancelled = true;
  }

  @override
  Future<void> stop() async {
    stops++;
    cancel();
  }
}

/// 用纹理的三个角验证实际显示方向，以及旋转后是否等比、完整地居中。
void _expectOrientedPreview(
  WidgetTester tester,
  PreviewBackendFake camera, {
  required bool front,
}) {
  final texture = find.byWidgetPredicate(
    (widget) => widget is Texture && widget.textureId == camera.textureId,
  );
  final box = tester.renderObject<RenderBox>(texture);
  final viewport = tester.getRect(
    find.ancestor(of: texture, matching: find.byType(Expanded)).first,
  );
  final rotatedSize = Size(camera.height.toDouble(), camera.width.toDouble());
  final fitted = applyBoxFit(BoxFit.contain, rotatedSize, viewport.size);
  final bounds = Alignment.center.inscribe(fitted.destination, viewport);

  expect(
    box.localToGlobal(Offset.zero),
    offsetMoreOrLessEquals(front ? bounds.bottomLeft : bounds.topRight),
  );
  expect(
    box.localToGlobal(Offset(box.size.width, 0)),
    offsetMoreOrLessEquals(front ? bounds.topLeft : bounds.bottomRight),
  );
  expect(
    box.localToGlobal(Offset(0, box.size.height)),
    offsetMoreOrLessEquals(front ? bounds.bottomRight : bounds.topLeft),
  );
}

void main() {
  test('启动途中停止，迟到结果不会恢复纹理', () async {
    final backend = PreviewBackendFake()..pending = Completer<int>();
    final container = ProviderContainer(
      overrides: [
        deviceOnlineProvider('phone').overrideWith((ref) => true),
        cameraBackendFactoryProvider.overrideWithValue((_, _) => backend),
      ],
    );
    addTearDown(container.dispose);
    container.listen(cameraPreviewProvider('phone'), (_, _) {});
    final controller = container.read(cameraPreviewProvider('phone').notifier);
    final starting = controller.start();
    await controller.stop();
    backend.pending!.complete(77);
    await starting;
    expect(container.read(cameraPreviewProvider('phone')).textureId, isNull);
    expect(backend.cancelled, true);
    expect(backend.stops, greaterThanOrEqualTo(1));
  });

  test('流结束后清理纹理，回到停止状态', () async {
    final backend = PreviewBackendFake();
    final container = ProviderContainer(
      overrides: [
        deviceOnlineProvider('phone').overrideWith((ref) => true),
        cameraBackendFactoryProvider.overrideWithValue((_, _) => backend),
      ],
    );
    addTearDown(container.dispose);
    container.listen(cameraPreviewProvider('phone'), (_, _) {});
    await container.read(cameraPreviewProvider('phone').notifier).start();
    expect(container.read(cameraPreviewProvider('phone')).textureId, 77);
    backend.exit.complete(1);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(cameraPreviewProvider('phone')).textureId, isNull);
    expect(
      container.read(cameraPreviewProvider('phone')).messageKey,
      'cameraDisconnected',
    );
  });

  for (final locale in ['zh', 'en']) {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      testWidgets('摄像头仅点击后启动，显示内嵌 Texture，移除即停止 $locale $brightness', (
        tester,
      ) async {
        final backend = PreviewBackendFake();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              deviceOnlineProvider('phone').overrideWith((ref) => true),
              captureSdkProvider('phone').overrideWith((ref) async => 36),
              captureHostSupportedProvider.overrideWithValue(true),
              concurrentCameraSupportedProvider('phone').overrideWith((ref) async => false),
              cameraBackendFactoryProvider.overrideWithValue((_, _) => backend),
            ],
            child: MaterialApp(
              locale: Locale(locale),
              theme: ThemeData(brightness: brightness),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizationsDelegate(),
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: const Scaffold(
                body: SizedBox(
                  width: 620,
                  height: 400,
                  child: CameraPreviewView(deviceId: 'phone'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(backend.starts, 0);
        expect(
          tester.widget<OutlinedButton>(find.widgetWithText(
            OutlinedButton, locale == 'zh' ? '拍照' : 'Take photo',
          )).onPressed,
          isNull,
        );
        await tester.tap(find.text(locale == 'zh' ? '开始预览' : 'Start preview'));
        await tester.pumpAndSettle();
        expect(tester.widget<Texture>(find.byType(Texture)).textureId, 77);
        expect(backend.starts, 1);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        expect(backend.cancelled, true);
        expect(backend.stops, greaterThanOrEqualTo(1));
      });
    }
  }

  testWidgets('不支持前后双摄时，下拉选择框不显示前后双摄入口', (tester) async {
    final backend = PreviewBackendFake();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deviceOnlineProvider('phone').overrideWith((ref) => true),
          captureSdkProvider('phone').overrideWith((ref) async => 33),
          captureHostSupportedProvider.overrideWithValue(true),
          concurrentCameraSupportedProvider('phone').overrideWith((ref) async => false),
          cameraBackendFactoryProvider.overrideWithValue((_, _) => backend),
        ],
        child: const MaterialApp(
          locale: Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: [
            AppLocalizationsDelegate(),
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: SizedBox(
              width: 620,
              height: 400,
              child: CameraPreviewView(deviceId: 'phone'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('后置镜头'));
    await tester.pumpAndSettle();
    expect(find.text('后置镜头'), findsWidgets);
    expect(find.text('前置镜头'), findsOneWidget);
    expect(find.text('前后双摄'), findsNothing);
  });

  Future<void> pumpPreview(
    WidgetTester tester,
    PreviewBackendFake backBackend,
    PreviewBackendFake frontBackend,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWithBuild(
            (_, _) => AppSettings(screenshotSavePath: Directory.systemTemp.path),
          ),
          deviceOnlineProvider('phone').overrideWith((ref) => true),
          captureSdkProvider('phone').overrideWith((ref) async => 33),
          captureHostSupportedProvider.overrideWithValue(true),
          concurrentCameraSupportedProvider('phone').overrideWith((ref) async => true),
          cameraBackendFactoryProvider.overrideWithValue((_, front) => front ? frontBackend : backBackend),
        ],
        child: const MaterialApp(
          locale: Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: [
            AppLocalizationsDelegate(),
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: SizedBox(
              width: 800,
              height: 500,
              child: CameraPreviewView(deviceId: 'phone'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  // 拍照从实际预览工具栏触发，原生通道只记录文件请求，不访问真实镜头。
  void mockPhotoSave(Future<Object?> Function(MethodCall) handler) {
    const channel = MethodChannel('anydeck/rust_texture');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, handler);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  Future<void> startPhotoPreview(WidgetTester tester, String mode) async {
    await pumpPreview(
      tester,
      PreviewBackendFake(),
      PreviewBackendFake(textureId: 78, height: 960),
    );
    if (mode != '后置镜头') {
      await tester.tap(find.text('后置镜头'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(mode).last);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('开始预览'));
    await tester.pumpAndSettle();
  }

  OutlinedButton shutter(WidgetTester tester, String label) =>
      tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, label));

  for (final (mode, button, front) in [
    ('后置镜头', '拍照', false),
    ('前置镜头', '拍照', true),
    ('前后双摄', '后置拍照', false),
    ('前后双摄', '前置拍照', true),
  ]) {
    testWidgets('$mode $button 保存所选纹理、预览方向和设置的目录', (tester) async {
      final calls = <MethodCall>[];
      final path = '${Directory.systemTemp.path}/photo.jpg';
      mockPhotoSave((call) async {
        calls.add(call);
        return path;
      });
      await startPhotoPreview(tester, mode);
      await tester.tap(find.text(button));
      await tester.pump();
      expect(calls.single.method, 'saveCameraPhoto');
      expect(calls.single.arguments, {
        'textureId': front ? 78 : 77,
        'directory': Directory.systemTemp.path,
        'front': front,
        'quarterTurns': front ? 3 : 1,
      });
      expect(find.text('照片已保存到 $path'), findsOneWidget);
      expect(find.byType(Texture), findsNWidgets(mode == '前后双摄' ? 2 : 1));
      await tester.pump(const Duration(seconds: 2));
      await tester.tap(find.text('停止预览'));
      await tester.pumpAndSettle();
      expect(shutter(tester, button).onPressed, isNull);
    });
  }

  testWidgets('首帧到达前即使已注册纹理也不能拍照', (tester) async {
    await pumpPreview(
      tester, PreviewBackendFake(width: 0), PreviewBackendFake(),
    );
    await tester.tap(find.text('开始预览'));
    await tester.pump();
    expect(shutter(tester, '拍照').onPressed, isNull);
    await tester.tap(find.text('停止预览'));
    await tester.pumpAndSettle();
  });

  testWidgets('双摄只有一路收到画面时，单独启用该镜头的快门', (tester) async {
    await pumpPreview(
      tester, PreviewBackendFake(width: 0), PreviewBackendFake(textureId: 78),
    );
    await tester.tap(find.text('后置镜头'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('前后双摄').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始预览'));
    await tester.pump();
    expect(shutter(tester, '后置拍照').onPressed, isNull);
    expect(shutter(tester, '前置拍照').onPressed, isNotNull);
    await tester.tap(find.text('停止预览'));
    await tester.pumpAndSettle();
  });

  testWidgets('保存中双击只提交一次，关闭预览后不弹出迟到的提示', (tester) async {
    final pending = Completer<String>();
    var writes = 0;
    mockPhotoSave((_) {
      writes++;
      return pending.future;
    });
    await startPhotoPreview(tester, '后置镜头');
    final press = shutter(tester, '拍照').onPressed!;
    press();
    press();
    await tester.pump();
    expect(writes, 1);
    expect(shutter(tester, '拍照').onPressed, isNull);
    await tester.pumpWidget(const SizedBox());
    pending.complete('photo.jpg');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('照片已保存'), findsNothing);
  });

  for (final (code, message) in [
    ('cameraPhotoNoFrame', '镜头暂时没有画面，请在预览恢复后拍照。'),
    ('cameraPhotoSaveFailed', '照片保存失败，请检查文件保存目录和可用空间。'),
  ]) {
    testWidgets('$code 时显示原因并恢复快门', (tester) async {
      mockPhotoSave((_) async => throw PlatformException(code: code));
      await startPhotoPreview(tester, '前置镜头');
      await tester.tap(find.text('拍照'));
      await tester.pump();
      expect(find.text(message), findsOneWidget);
      expect(shutter(tester, '拍照').onPressed, isNotNull);
      expect(find.byType(Texture), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.tap(find.text('停止预览'));
      await tester.pumpAndSettle();
    });
  }

  testWidgets('旧 macOS 宿主缺少拍照方法时提示重新打开新版 AnyDeck', (tester) async {
    mockPhotoSave((_) async => throw MissingPluginException());
    await startPhotoPreview(tester, '后置镜头');
    await tester.tap(find.text('拍照'));
    await tester.pump();
    expect(find.text('当前运行的 AnyDeck 缺少拍照组件，请完全退出并打开新版 AnyDeck。'), findsOneWidget);
    expect(shutter(tester, '拍照').onPressed, isNotNull);
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.text('停止预览'));
    await tester.pumpAndSettle();
  });

  for (final front in [false, true]) {
    final lens = front ? '前置镜头' : '后置镜头';
    final turn = front ? '逆时针' : '顺时针';
    testWidgets('$lens 单摄预览按原比例 $turn 旋转 90°', (tester) async {
      final backBackend = PreviewBackendFake();
      final frontBackend = PreviewBackendFake(textureId: 78, height: 960);
      await pumpPreview(tester, backBackend, frontBackend);
      if (front) {
        await tester.tap(find.text('后置镜头'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(lens).last);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('开始预览'));
      await tester.pumpAndSettle();
      _expectOrientedPreview(tester, front ? frontBackend : backBackend, front: front);
      await tester.tap(find.text('停止预览'));
      await tester.pumpAndSettle();
    });
  }

  testWidgets('支持前后双摄时，两路预览分别按各自的方向和比例显示', (tester) async {
    final backBackend = PreviewBackendFake();
    final frontBackend = PreviewBackendFake(textureId: 78, height: 960);
    await pumpPreview(tester, backBackend, frontBackend);
    await tester.tap(find.text('后置镜头'));
    await tester.pumpAndSettle();
    expect(find.text('前后双摄'), findsOneWidget);
    await tester.tap(find.text('前后双摄').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('开始预览'));
    await tester.pumpAndSettle();

    expect(backBackend.starts, 1);
    expect(frontBackend.starts, 1);

    final textures = tester.widgetList<Texture>(find.byType(Texture)).toList();
    expect(textures.length, 2);
    _expectOrientedPreview(tester, backBackend, front: false);
    _expectOrientedPreview(tester, frontBackend, front: true);

    await tester.tap(find.text('停止预览'));
    await tester.pumpAndSettle();

    expect(backBackend.stops, greaterThanOrEqualTo(1));
    expect(frontBackend.stops, greaterThanOrEqualTo(1));
  });

  testWidgets('控制 Tab 摄像头弹窗打开不自动启动，关闭即释放会话', (tester) async {
    tester.view.physicalSize = const Size(720, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final backend = PreviewBackendFake();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deviceOnlineProvider('phone').overrideWith((ref) => true),
          captureSdkProvider('phone').overrideWith((ref) async => 36),
          captureHostSupportedProvider.overrideWithValue(true),
          concurrentCameraSupportedProvider('phone').overrideWith((ref) async => false),
          cameraBackendFactoryProvider.overrideWithValue((_, _) => backend),
        ],
        child: const MaterialApp(
          locale: Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: [
            AppLocalizationsDelegate(),
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(body: CameraPreviewDialog(deviceId: 'phone')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(backend.starts, 0);
    await tester.tap(find.text('开始预览'));
    await tester.pumpAndSettle();
    expect(backend.starts, 1);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(backend.cancelled, true);
    expect(backend.stops, greaterThanOrEqualTo(1));
  });
}
