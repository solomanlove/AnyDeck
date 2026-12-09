import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/l10n/tables/app_l10n_virtual_camera.dart';
import 'package:any_deck/app/widget/app_dropdown.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/core/scrcpy/device_capture_compatibility.dart';
import 'package:any_deck/core/virtual_camera/virtual_camera_controller.dart';
import 'package:any_deck/features/apps/widgets/camera_preview_view.dart';
import 'package:any_deck/features/apps/widgets/microphone_controls.dart';
import 'package:any_deck/features/control/widgets/virtual_camera_controls.dart';
import 'package:any_deck/features/overview/settings/desktop_extension_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const channel = MethodChannel('anydeck/virtual_camera');
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Widget app(
    Widget child, {
    String locale = 'zh',
    Brightness brightness = Brightness.light,
    int sdk = 36,
    List<DiscoveredDevice> devices = const [],
  }) => ProviderScope(
    overrides: [
      virtualCameraHostProvider.overrideWithValue(true),
      virtualCameraPathsProvider.overrideWith(
        (_) async => {'adbPath': '/test/adb', 'jarPath': '/test/server.jar'},
      ),
      discoveredDevicesProvider.overrideWith((ref) => Stream.value(devices)),
      deviceOnlineProvider('phone').overrideWith((ref) => true),
      captureSdkProvider('phone').overrideWith((ref) async => sdk),
      captureHostSupportedProvider.overrideWithValue(true),
      concurrentCameraSupportedProvider(
        'phone',
      ).overrideWith((ref) async => false),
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
      home: Scaffold(body: child),
    ),
  );

  test('系统摄像头的中英文键完整一致', () {
    expect(virtualCameraZh.keys.toSet(), virtualCameraEn.keys.toSet());
    expect(virtualCameraEn.values.every((text) => text.isNotEmpty), true);
  });

  testWidgets('无手机时仍可在电脑扩展中安装摄像头，且不会开始采集', (tester) async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return {
        'supported': true,
        'installed': false,
        'activation': 'notInstalled',
      };
    });
    await tester.pumpWidget(
      app(const SingleChildScrollView(child: DesktopExtensionSettings())),
    );
    await tester.pumpAndSettle();
    expect(find.text('请连接一台 Android 设备'), findsOneWidget);
    expect(find.text('手机麦克风'), findsOneWidget);
    expect(find.byType(MicrophoneControls), findsNothing);
    await tester.tap(find.text('安装摄像头扩展'));
    await tester.pumpAndSettle();
    expect(calls.where((call) => call != 'status'), ['activate']);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('电脑扩展只列出在线 Android，选择后相机和麦克风绑定到同一台手机', (tester) async {
    final calls = <String>[];
    final lenses = <bool>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'configure') {
        expect(call.arguments['deviceId'], 'phone');
        lenses.add(call.arguments['front'] as bool);
      }
      return {
        'supported': true,
        'installed': true,
        'activation': 'ready',
        'enabled': lenses.isNotEmpty,
        'deviceId': 'phone',
        'front': lenses.lastOrNull,
      };
    });
    await tester.pumpWidget(
      app(
        const SingleChildScrollView(child: DesktopExtensionSettings()),
        devices: const [
          DiscoveredDevice(id: 'phone', status: 'device', model: 'Android A'),
          DiscoveredDevice(id: 'other', status: 'device', model: 'Android B'),
          DiscoveredDevice(id: 'off', status: 'offline'),
          DiscoveredDevice(id: 'ios', status: 'device', isIos: true),
          DiscoveredDevice(id: 'hdc', status: 'device', isHarmony: true),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<VirtualCameraControls>(find.byType(VirtualCameraControls))
          .deviceId,
      isNull,
    );
    await tester.tap(find.byType(AppDropdownFormField<String>));
    await tester.pumpAndSettle();
    expect(find.text('Android B · other'), findsWidgets);
    for (final id in ['off', 'ios', 'hdc']) {
      expect(find.text(id), findsNothing);
    }
    await tester.tap(find.text('Android A · phone').last);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<VirtualCameraControls>(find.byType(VirtualCameraControls))
          .deviceId,
      'phone',
    );
    expect(
      tester
          .widget<MicrophoneControls>(find.byType(MicrophoneControls))
          .deviceId,
      'phone',
    );
    expect(calls.where((call) => call != 'status'), isEmpty);
    await tester.tap(find.text('更新摄像头扩展'));
    await tester.pumpAndSettle();
    expect(calls.where((call) => call != 'status'), ['activate']);
    await tester.ensureVisible(find.text('前置镜头'));
    await tester.tap(find.text('前置镜头'));
    await tester.pumpAndSettle();
    expect(lenses, isEmpty);
    final toggle = find.byKey(const ValueKey('virtual-camera-enable'));
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(lenses, [true]);
    await tester.ensureVisible(find.text('后置镜头'));
    await tester.tap(find.text('后置镜头'));
    await tester.pumpAndSettle();
    expect(lenses, [true, false]);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  for (final locale in ['zh', 'en']) {
    testWidgets('无开发团队签名时先解释限制并禁用共享 $locale', (tester) async {
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => {
          'supported': true,
          'installed': true,
          'activation': 'ready',
          'hostCanShare': false,
          'managementBlocker': 'virtualCameraSigningRequired',
          'activationError': 'virtualCameraApplicationsRequired',
        },
      );
      await tester.pumpWidget(
        app(const VirtualCameraControls(deviceId: 'phone'), locale: locale),
      );
      await tester.pumpAndSettle();
      final messages = locale == 'zh' ? virtualCameraZh : virtualCameraEn;
      final text = AppLocalizations(Locale(locale));
      expect(find.text(text.t('cameraBack')), findsOneWidget);
      expect(find.text(text.t('cameraFront')), findsOneWidget);
      expect(
        find.text(messages['virtualCameraApplicationsRequired']!),
        findsNothing,
      );
      expect(find.text(messages['virtualCameraUpdate']!), findsNothing);
      expect(find.text(messages['virtualCameraUninstall']!), findsNothing);
      final lens = find.byKey(const ValueKey('virtual-camera-lens'));
      await tester.tap(find.text(text.t('cameraFront')));
      await tester.pumpAndSettle();
      expect(tester.widget<SegmentedButton<bool>>(lens).selected, {true});
      expect(
        find.text(messages['virtualCameraHostSigningRequired']!),
        findsOneWidget,
      );
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged,
        isNull,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    for (final error in [
      'virtualCameraQueueFailed',
      'virtualCameraStreamRejected',
    ]) {
      testWidgets('送帧失败时显示对应错误并允许停止 $error $locale', (tester) async {
        messenger.setMockMethodCallHandler(
          channel,
          (_) async => {
            'supported': true,
            'installed': true,
            'activation': 'ready',
            'enabled': true,
            'deviceId': 'phone',
            'error': error,
          },
        );
        await tester.pumpWidget(
          app(const VirtualCameraControls(deviceId: 'phone'), locale: locale),
        );
        await tester.pumpAndSettle();
        final messages = locale == 'zh' ? virtualCameraZh : virtualCameraEn;
        expect(find.text(messages[error]!), findsOneWidget);
        expect(find.text(messages['virtualCameraFailed']!), findsNothing);
        final toggle = tester.widget<SwitchListTile>(
          find.byType(SwitchListTile),
        );
        expect(toggle.value, isTrue);
        expect(toggle.onChanged, isNotNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      });
    }

    for (final brightness in Brightness.values) {
      testWidgets('扩展安装待批准在功能入口打开设置并等待真实状态 $locale $brightness', (
        tester,
      ) async {
        var activation = 'notInstalled';
        final calls = <String>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          if (call.method == 'activate') activation = 'needsApproval';
          if (call.method == 'openSettings') return null;
          return {
            'supported': true,
            'installed': activation == 'ready',
            'activation': activation,
          };
        });
        await tester.pumpWidget(
          app(
            const SizedBox(
              width: 340,
              height: 280,
              child: SingleChildScrollView(
                child: VirtualCameraControls(deviceId: 'phone'),
              ),
            ),
            locale: locale,
            brightness: brightness,
          ),
        );
        await tester.pumpAndSettle();
        final text = AppLocalizations(Locale(locale));
        await tester.ensureVisible(find.text(text.t('virtualCameraInstall')));
        await tester.tap(find.text(text.t('virtualCameraInstall')));
        await tester.pumpAndSettle();
        expect(find.text(text.t('virtualCameraInstall')), findsNothing);
        expect(find.text(text.t('virtualCameraNeedsApproval')), findsOneWidget);
        final open = find.byKey(const ValueKey('virtual-camera-open-settings'));
        await tester.ensureVisible(open);
        await tester.tap(open);
        await tester.pumpAndSettle();
        expect(calls.where((method) => method != 'status'), [
          'activate',
          'openSettings',
        ]);
        expect(
          calls.where((method) => method == 'status').length,
          greaterThanOrEqualTo(2),
        );
        expect(
          tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged,
          isNull,
        );
        activation = 'ready';
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(find.text(text.t('virtualCameraReady')), findsOneWidget);
        expect(open, findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      });

      testWidgets('小窗口显示扩展状态并允许停止共享 $locale $brightness', (tester) async {
        var enabled = true;
        final calls = <String>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          if (call.method == 'configure') {
            expect(call.arguments, {'enabled': false});
            enabled = false;
          }
          return {
            'supported': true,
            'installed': true,
            'activation': 'ready',
            'enabled': enabled,
            'deviceId': 'phone',
            'streaming': enabled,
          };
        });
        await tester.pumpWidget(
          app(
            const SizedBox(
              width: 340,
              height: 260,
              child: SingleChildScrollView(
                child: VirtualCameraControls(deviceId: 'phone'),
              ),
            ),
            locale: locale,
            brightness: brightness,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(calls, ['status']);
        await tester.ensureVisible(
          find.byKey(const ValueKey('virtual-camera-enable')),
        );
        await tester.pumpAndSettle();
        final toggle = tester.widget<SwitchListTile>(
          find.byType(SwitchListTile),
        );
        expect(toggle.value, true);
        toggle.onChanged!(false);
        await tester.pumpAndSettle();
        expect(enabled, false);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      });
    }
  }

  testWidgets('扩展已登记但设备尚未发布时可卸载恢复', (tester) async {
    final calls = <String>[];
    var activation = 'registered';
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'deactivate') activation = 'notInstalled';
      return {'supported': true, 'installed': false, 'activation': activation};
    });
    await tester.pumpWidget(app(const VirtualCameraControls(deviceId: null)));
    await tester.pumpAndSettle();
    expect(
      find.text(virtualCameraZh['virtualCameraWaitingForDevice']!),
      findsOneWidget,
    );
    expect(find.text('安装摄像头扩展'), findsNothing);
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged,
      isNull,
    );
    await tester.tap(find.text('卸载摄像头扩展'));
    await tester.pumpAndSettle();
    expect(calls.where((method) => method != 'status'), ['deactivate']);
    expect(find.text('安装摄像头扩展'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('旧 Android 设备无法开启系统摄像头', (tester) async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => {
        'supported': true,
        'installed': true,
        'activation': 'ready',
      },
    );
    await tester.pumpWidget(
      app(const VirtualCameraControls(deviceId: 'phone'), sdk: 30),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged,
      isNull,
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('旧摄像头设备仍可见时新扩展待批准入口不会消失', (tester) async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'openSettings') return null;
      return {
        'supported': true,
        'installed': true,
        'activation': 'needsApproval',
      };
    });
    await tester.pumpWidget(
      app(const VirtualCameraControls(deviceId: 'phone')),
    );
    await tester.pumpAndSettle();
    final open = find.byKey(const ValueKey('virtual-camera-open-settings'));
    expect(open, findsOneWidget);
    expect(
      find.text(virtualCameraZh['virtualCameraNeedsApproval']!),
      findsOneWidget,
    );
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged,
      isNull,
    );
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(open, findsOneWidget);
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged,
      isNull,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('共享手机镜头时禁用本地预览，关闭预览UI不会停止共享', (tester) async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return {
        'supported': true,
        'installed': true,
        'activation': 'ready',
        'enabled': true,
        'deviceId': 'phone',
      };
    });
    await tester.pumpWidget(
      app(
        const SizedBox(
          width: 620,
          height: 400,
          child: CameraPreviewView(deviceId: 'phone'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '开始预览'),
    );
    expect(button.onPressed, isNull);
    expect(find.byType(VirtualCameraControls), findsNothing);
    expect(find.byType(MicrophoneControls), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(calls, ['status']);
  });

  testWidgets('缺少扩展签名仍展示真实安装错误且不会提供批准跳转', (tester) async {
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => {
        'supported': true,
        'installed': false,
        'activation': 'error',
        'error': 'virtualCameraSigningRequired',
      },
    );
    await tester.pumpWidget(
      app(const VirtualCameraControls(deviceId: 'phone')),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(virtualCameraZh['virtualCameraSigningRequired']!),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('virtual-camera-open-settings')),
      findsNothing,
    );
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged,
      isNull,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
