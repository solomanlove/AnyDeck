import 'dart:async';

import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/core/scrcpy/embedded_camera_backend.dart';
import 'package:any_deck/core/scrcpy/device_capture_compatibility.dart';
import 'package:any_deck/features/apps/controller/camera_preview_controller.dart';
import 'package:any_deck/features/apps/widgets/camera_preview_view.dart';
import 'package:any_deck/features/control/widgets/camera_preview_dialog.dart';
import 'package:flutter/material.dart';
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
void _expectClockwisePreview(WidgetTester tester, PreviewBackendFake camera) {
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
    offsetMoreOrLessEquals(bounds.topRight),
  );
  expect(
    box.localToGlobal(Offset(box.size.width, 0)),
    offsetMoreOrLessEquals(bounds.bottomRight),
  );
  expect(
    box.localToGlobal(Offset(0, box.size.height)),
    offsetMoreOrLessEquals(bounds.topLeft),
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

  for (final front in [false, true]) {
    final lens = front ? '前置镜头' : '后置镜头';
    testWidgets('$lens 单摄预览按原比例顺时针旋转 90°', (tester) async {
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
      _expectClockwisePreview(tester, front ? frontBackend : backBackend);
      await tester.tap(find.text('停止预览'));
      await tester.pumpAndSettle();
    });
  }

  testWidgets('支持前后双摄时，两路预览分别按各自比例顺时针旋转 90°', (tester) async {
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
    _expectClockwisePreview(tester, backBackend);
    _expectClockwisePreview(tester, frontBackend);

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
