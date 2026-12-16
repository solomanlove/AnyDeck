// 模拟原生采集返回的实际 MOV 路径，验证 USB 和 AirPlay 的投屏窗口提示。
import 'dart:async';
import 'dart:io';

import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/settings/app_settings_controller.dart';
import 'package:any_deck/app/widget/recording_saved_notifications.dart';
import 'package:any_deck/app/window/mirror/ios_mirror_toolbar.dart';
import 'package:any_deck/app/window/mirror/mirror_toolbar_button.dart';
import 'package:any_deck/core/ios/ios_control_provider.dart';
import 'package:any_deck/core/ios/ios_device_service.dart';
import 'package:any_deck/core/ios/ios_mirror_service.dart';
import 'package:any_deck/core/ios/ios_usb_mirror_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/host_recording_fakes.dart';

class _Usb extends IosUsbMirrorService {
  final saved = Completer<String>();
  String? requestedPath;
  int stops = 0;

  @override
  int? texture(String udid) => 3;

  @override
  Future<void> startRecording(String udid, String path) async {
    requestedPath = path;
  }

  @override
  Future<String> stopRecording(String udid) {
    stops++;
    return saved.future;
  }
}

class _Ios extends IosDeviceService {
  final _usb = _Usb();
  @override
  _Usb get usbMirror => _usb;
}

void main() {
  testWidgets('投屏窗口关闭后，主窗口独立接收原生成功路径', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: const [AppLocalizationsDelegate()],
          builder: (_, child) => RecordingSavedNotifications(child: child!),
          home: const Scaffold(),
        ),
      ),
    );
    final path = File('USB 录屏/已完成.mov').absolute.path;
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'anydeck/recording_saved',
      const StandardMethodCodec().encodeMethodCall(MethodCall('saved', path)),
      null,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining(path), findsOneWidget);
    expect(find.text('Open file'), findsOneWidget);
    expect(find.text('Open folder'), findsOneWidget);
  });

  for (final (airplay, nativeEnd) in [
    (false, false),
    (true, false),
    (false, true),
    (true, true),
  ]) {
    testWidgets(
      '${airplay ? "AirPlay" : "USB"} 录屏${nativeEnd ? "自行" : "请求"}收尾后展示实际 MOV 与操作',
      (tester) async {
        final ios = _Ios();
        final saved = Completer<String>();
        var airplayStops = 0;
        String? airplayRequested;
        const channel = MethodChannel('anydeck/rust_texture');
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          expect(call.arguments['handle'], 12);
          if (call.method == 'startRecording') {
            airplayRequested = call.arguments['path'] as String;
            return null;
          }
          expect(call.method, 'stopRecording');
          airplayStops++;
          return saved.future;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final container = ProviderContainer.test(
          overrides: [
            iosDeviceServiceProvider.overrideWithValue(ios),
            iosControlCallProvider.overrideWithValue(
              (udid, action, [args = const {}]) async => {'ready': false},
            ),
            appSettingsProvider.overrideWith(
              () => RecordingTestSettings('', false),
            ),
          ],
        );
        final visible = ValueNotifier(true);
        addTearDown(visible.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              localizationsDelegates: const [AppLocalizationsDelegate()],
              builder: (_, child) => RecordingSavedNotifications(child: child!),
              home: Scaffold(
                body: ValueListenableBuilder(
                  valueListenable: visible,
                  builder: (_, show, _) => show
                      ? IosMirrorToolbar(
                          deviceId: 'phone',
                          isAirplay: airplay,
                          airplayHandle: airplay ? 12 : null,
                          onScreenshot: () {},
                          onSaveScreenshot: () {},
                        )
                      : const SizedBox(),
                ),
              ),
            ),
          ),
        );
        final button = find.byKey(const ValueKey('ios-usb-record-toggle'));
        await tester.tap(button);
        // 红点持续动画，按指定时间推进，验证跨分钟计时。
        await tester.pump();
        await tester.pump();
        expect(find.byType(MirrorPulsingRecordBadge), findsOneWidget);
        final stop = tester.widget<Icon>(find.byIcon(MirrorToolIcons.square));
        expect(stop.color, Colors.red);
        expect(tester.widget<Text>(find.text('00:00')).style?.color, Colors.red);
        await tester.pump(const Duration(seconds: 61));
        expect(find.text('01:01'), findsOneWidget);
        final requested = (airplay
            ? airplayRequested
            : ios.usbMirror.requestedPath)!;
        expect(requested, endsWith('.mov'));
        if (nativeEnd) {
          await messenger.handlePlatformMessage(
            'anydeck/recording_saved',
            const StandardMethodCodec().encodeMethodCall(
              MethodCall('saved', requested),
            ),
            (_) {},
          );
          await tester.pumpAndSettle();
          expect(find.byType(MirrorPulsingRecordBadge), findsNothing);
          expect(find.text('01:01'), findsNothing);
          expect(find.byIcon(MirrorToolIcons.video), findsOneWidget);
          expect(find.textContaining(requested), findsOneWidget);
          expect(find.text('Open file'), findsOneWidget);
          expect(find.text('Open folder'), findsOneWidget);
          visible.value = false;
          await tester.pumpAndSettle();
          expect(airplay ? airplayStops : ios.usbMirror.stops, 0);
          return;
        }
        // USB 手动停止后切换界面，AirPlay 收起仍在录制的工具栏，两种收尾都只执行一次。
        if (!airplay) await tester.tap(button);
        visible.value = false;
        await tester.pumpAndSettle();
        expect(find.text('Open file'), findsNothing);
        expect(airplay ? airplayStops : ios.usbMirror.stops, 1);
        final actual = File('native results/完成.mov').absolute.path;
        (airplay ? saved : ios.usbMirror.saved).complete(actual);
        await tester.pumpAndSettle();
        expect(find.textContaining(actual), findsOneWidget);
        expect(find.text('Open file'), findsOneWidget);
        expect(find.text('Open folder'), findsOneWidget);
      },
    );
  }
}
