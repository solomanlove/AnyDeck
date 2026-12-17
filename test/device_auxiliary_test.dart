import 'dart:async';

import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/widget/compact_switch.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/core/scrcpy/auxiliary_backend.dart';
import 'package:any_deck/core/scrcpy/device_capture_compatibility.dart';
import 'package:any_deck/core/virtual_camera/virtual_camera_controller.dart';
import 'package:any_deck/core/virtual_microphone/microphone_controller.dart';
import 'package:any_deck/core/virtual_microphone/microphone_driver.dart';
import 'package:any_deck/features/apps/controller/device_auxiliary_controller.dart';
import 'package:any_deck/features/apps/widgets/camera_preview_view.dart';
import 'package:any_deck/features/apps/widgets/device_clipboard_view.dart';
import 'package:any_deck/features/apps/widgets/microphone_controls.dart';
import 'package:any_deck/features/overview/settings/desktop_extension_settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 所有传感器和剪贴板会话均替换为内存 fake。
class AuxiliaryFake implements AuxiliaryBackend {
  int starts = 0;
  int stops = 0;
  bool cancelled = false;
  bool muted = false;
  Completer<void>? pending;
  final texts = StreamController<String>.broadcast();
  final exit = Completer<void>();
  @override
  Stream<String> get clipboard => texts.stream;
  @override
  Future<void> get exited => exit.future;
  @override
  Future<void> start() async {
    starts++;
    await pending?.future;
  }

  @override
  Future<void> mute(bool value) async {
    muted = value;
  }

  @override
  Future<void> refresh() async {}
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

const mic = (deviceId: 'phone', microphone: true);
const clip = (deviceId: 'phone', microphone: false);
void main() {
  ProviderContainer container(AuxiliaryFake fake, {int? sdk = 31}) =>
      ProviderContainer(
        overrides: [
          captureSdkProvider('phone').overrideWith((ref) async => sdk),
          captureHostSupportedProvider.overrideWithValue(true),
          deviceOnlineProvider('phone').overrideWith((ref) => true),
          auxiliaryBackendFactoryProvider.overrideWithValue((_, _) => fake),
        ],
      );

  test('未安装或未加载驱动时不启动手机录音', () async {
    for (final status in [MicDriver.missing, MicDriver.restart]) {
      final fake = AuxiliaryFake();
      final scope = ProviderContainer(
        overrides: [
          captureHostSupportedProvider.overrideWithValue(true),
          captureSdkProvider('phone').overrideWith((_) async => 31),
          deviceOnlineProvider('phone').overrideWith((_) => true),
          micDriverProvider.overrideWith((_) async => status),
          sharedMicFactoryProvider.overrideWithValue((_) => fake),
        ],
      );
      scope.listen(micDriverProvider, (_, _) {});
      scope.listen(captureSdkProvider('phone'), (_, _) {});
      await scope.read(micDriverProvider.future);
      await scope.read(captureSdkProvider('phone').future);
      await scope.read(sharedMicProvider.notifier).start('phone');
      expect(fake.starts, 0);
      scope.dispose();
      await fake.texts.close();
    }
  });

  test('共享启动期间关闭，迟到的启动结果不能重新打开麦克风', () async {
    final fake = AuxiliaryFake()..pending = Completer<void>();
    final scope = ProviderContainer(
      overrides: [
        captureHostSupportedProvider.overrideWithValue(true),
        captureSdkProvider('phone').overrideWith((_) async => 30),
        deviceOnlineProvider('phone').overrideWith((_) => true),
        micDriverProvider.overrideWith((_) async => MicDriver.ready),
        sharedMicFactoryProvider.overrideWithValue((_) => fake),
      ],
    );
    addTearDown(scope.dispose);
    addTearDown(fake.texts.close);
    scope.listen(micDriverProvider, (_, _) {});
    scope.listen(captureSdkProvider('phone'), (_, _) {});
    await scope.read(micDriverProvider.future);
    await scope.read(captureSdkProvider('phone').future);
    final controller = scope.read(sharedMicProvider.notifier);
    final starting = controller.start('phone');
    expect(fake.starts, 1);
    await controller.stop();
    fake.pending!.complete();
    await starting;
    expect(scope.read(sharedMicProvider).id, isNull);
    expect(fake.stops, 1);
  });

  testWidgets('共享与监听互斥，离开设置继续采集，异常退出释放会话', (tester) async {
    final fake = AuxiliaryFake();
    addTearDown(fake.texts.close);
    final visible = ValueNotifier(true);
    addTearDown(visible.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          discoveredDevicesProvider.overrideWith(
            (_) => Stream.value(const [
              DiscoveredDevice(id: 'phone', status: 'device'),
            ]),
          ),
          virtualCameraHostProvider.overrideWithValue(false),
          captureHostSupportedProvider.overrideWithValue(true),
          captureSdkProvider('phone').overrideWith((_) async => 30),
          deviceOnlineProvider('phone').overrideWith((_) => true),
          micDriverProvider.overrideWith((_) async => MicDriver.ready),
          sharedMicFactoryProvider.overrideWithValue((_) => fake),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizationsDelegate(),
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: visible,
              builder: (_, show, _) => show
                  ? const SingleChildScrollView(child: DesktopExtensionSettings())
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('virtual-microphone-enable'));
    expect(fake.starts, 0);
    expect(tester.widget<CompactSwitchTile>(toggle).onChanged, isNotNull);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(fake.starts, 1);
    expect(tester.widget<CompactSwitchTile>(toggle).value, isTrue);
    final monitor = find.widgetWithText(FilledButton, '开启麦克风');
    expect(tester.widget<FilledButton>(monitor).onPressed, isNull);
    visible.value = false;
    await tester.pumpAndSettle();
    expect(fake.cancelled, isFalse);
    fake.exit.complete();
    await tester.pumpAndSettle();
    expect(fake.stops, 1);
  });

  test('Android 10 和未知版本不启动麦克风', () async {
    for (final sdk in [29, null]) {
      final fake = AuxiliaryFake();
      final scope = container(fake, sdk: sdk);
      scope.listen(deviceAuxiliaryProvider(mic), (_, _) {});
      await scope.read(deviceAuxiliaryProvider(mic).notifier).start();
      expect(fake.starts, 0);
      expect(
        scope.read(deviceAuxiliaryProvider(mic)).messageKey,
        'auxUnsupported',
      );
      scope.dispose();
      await fake.texts.close();
    }
  });
  test('Android 11 可独立启停麦克风，静音不停止采集', () async {
    final fake = AuxiliaryFake();
    final scope = container(fake, sdk: 30);
    addTearDown(scope.dispose);
    addTearDown(fake.texts.close);
    scope.listen(deviceAuxiliaryProvider(mic), (_, _) {});
    final controller = scope.read(deviceAuxiliaryProvider(mic).notifier);
    await controller.start();
    await controller.toggleMute();
    expect(fake.muted, true);
    expect(fake.stops, 0);
    expect(scope.read(deviceAuxiliaryProvider(mic)).active, true);
    await controller.stop();
    expect(fake.cancelled, true);
    expect(fake.stops, 1);
  });
  test('启动中停止后忽略迟到完成', () async {
    final fake = AuxiliaryFake()..pending = Completer<void>();
    final scope = container(fake);
    addTearDown(scope.dispose);
    addTearDown(fake.texts.close);
    scope.listen(deviceAuxiliaryProvider(mic), (_, _) {});
    final controller = scope.read(deviceAuxiliaryProvider(mic).notifier);
    final start = controller.start();
    await Future<void>.delayed(Duration.zero);
    await controller.stop();
    fake.pending!.complete();
    await start;
    expect(scope.read(deviceAuxiliaryProvider(mic)).active, false);
    expect(fake.cancelled, true);
  });
  test('剪贴板按时间倒序保存在本地列表中，最新一条在最顶部', () async {
    final fake = AuxiliaryFake();
    final scope = container(fake);
    addTearDown(scope.dispose);
    addTearDown(fake.texts.close);
    scope.listen(deviceAuxiliaryProvider(clip), (_, _) {});
    final controller = scope.read(deviceAuxiliaryProvider(clip).notifier);
    await controller.start();
    fake.texts.add('旧内容');
    await Future<void>.delayed(const Duration(milliseconds: 130));
    fake.texts.add('新内容🙂');
    await Future<void>.delayed(const Duration(milliseconds: 130));
    final state = scope.read(deviceAuxiliaryProvider(clip));
    expect(state.history.length, 2);
    expect(state.history.first.text, '新内容🙂');
    expect(state.history[1].text, '旧内容');
    expect(state.text, '新内容🙂');
    controller.clearHistory();
    expect(scope.read(deviceAuxiliaryProvider(clip)).history, isEmpty);
  });
  test('剪贴板只保留最新内容，连接结束清空文本', () async {
    final fake = AuxiliaryFake();
    final scope = container(fake);
    addTearDown(scope.dispose);
    addTearDown(fake.texts.close);
    scope.listen(deviceAuxiliaryProvider(clip), (_, _) {});
    await scope.read(deviceAuxiliaryProvider(clip).notifier).start();
    fake.texts.add('旧内容');
    fake.texts.add('手机🙂剪贴板');
    await Future<void>.delayed(const Duration(milliseconds: 130));
    expect(scope.read(deviceAuxiliaryProvider(clip)).text, '手机🙂剪贴板');
    fake.exit.complete();
    await Future<void>.delayed(Duration.zero);
    expect(scope.read(deviceAuxiliaryProvider(clip)).text, isNull);
    expect(fake.cancelled, true);
  });

  testWidgets('深色窄窗中同型号来源按通道显示标签，悬停可查看完整连接标识', (tester) async {
    const model = 'Android Phone With A Very Long Model Name';
    const sources = {
      'phone': 'USB',
      '192.168.1.8:5555': 'TCP/IP',
      'adb-phone-xyz (2)._adb-tls-connect._tcp': 'Wi-Fi',
      '192.168.1.8:37001': 'Wi-Fi',
      'emulator-5554': 'Emulator',
    };
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          discoveredDevicesProvider.overrideWith(
            (_) => Stream.value([
              for (final id in sources.keys)
                DiscoveredDevice(id: id, status: 'device', model: model),
            ]),
          ),
          virtualCameraHostProvider.overrideWithValue(false),
          captureHostSupportedProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          theme: ThemeData.dark(),
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizationsDelegate(),
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: const Scaffold(
            body: SizedBox(
              width: 320,
              child: SingleChildScrollView(child: DesktopExtensionSettings()),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('desktop-extension-device')));
    await tester.pumpAndSettle();
    for (final id in sources.keys) {
      final tooltip = find.ancestor(
        of: find.text('$model · $id'),
        matching: find.byType(Tooltip),
      );
      expect(tester.widget<Tooltip>(tooltip).message, '$model · $id');
      expect(
        find.descendant(of: tooltip, matching: find.text(sources[id]!)),
        findsOneWidget,
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('电脑扩展切换设备或离开页面会释放麦克风，选择设备不会自动采集', (tester) async {
    const wifi = 'adb-A-xyz._adb-tls-connect._tcp';
    final phones = {'A': AuxiliaryFake(), wifi: AuxiliaryFake()};
    addTearDown(() async {
      for (final fake in phones.values) {
        await fake.texts.close();
      }
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          discoveredDevicesProvider.overrideWith(
            (_) => Stream.value(const [
              DiscoveredDevice(id: 'A', status: 'device'),
              DiscoveredDevice(id: wifi, status: 'device'),
            ]),
          ),
          virtualCameraHostProvider.overrideWithValue(false),
          captureHostSupportedProvider.overrideWithValue(true),
          for (final id in phones.keys) ...[
            deviceOnlineProvider(id).overrideWith((_) => true),
            captureSdkProvider(id).overrideWith((_) async => 31),
          ],
          auxiliaryBackendFactoryProvider.overrideWithValue(
            (id, _) => phones[id]!,
          ),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizationsDelegate(),
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: const Scaffold(
            body: SingleChildScrollView(child: DesktopExtensionSettings()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final id in phones.keys) {
      final button = find.byKey(const ValueKey('desktop-extension-device'));
      final bounds = tester.getRect(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      // 菜单以整个按钮为锚点，切换前标出当前来源。
      final items = find.byType(PopupMenuItem<String>);
      final first = tester.getRect(items.first);
      expect(first.left, closeTo(bounds.left, 0.5));
      expect(first.right, closeTo(bounds.right, 0.5));
      expect(first.top, greaterThan(bounds.bottom));
      if (id == wifi) {
        expect(
          find.descendant(of: items.first, matching: find.byIcon(Icons.check)),
          findsOneWidget,
        );
      }
      await tester.tap(find.text(id).last);
      await tester.pumpAndSettle();
      final tag = find.text(id == wifi ? 'Wi-Fi' : 'USB');
      expect(find.descendant(of: button, matching: tag), findsOneWidget);
      if (id == wifi) expect(phones['A']!.stops, 1);
      expect(phones[id]!.starts, 0);
      await tester.tap(find.text('开启麦克风'));
      await tester.pumpAndSettle();
      expect(phones[id]!.starts, 1);
      await tester.tap(find.text('监听静音'));
      await tester.pumpAndSettle();
      expect(phones[id]!.muted, isTrue);
      expect(phones[id]!.stops, 0);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(phones[wifi]!.stops, 1);
  });

  for (final locale in ['zh', 'en']) {
    for (final brightness in Brightness.values) {
      for (final sdk in [29, 30, 31]) {
        testWidgets('版本门槛显示与按钮状态 $locale $brightness API $sdk', (tester) async {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                captureSdkProvider('phone').overrideWith((ref) async => sdk),
                captureHostSupportedProvider.overrideWithValue(true),
                deviceOnlineProvider('phone').overrideWith((ref) => true),
                // 版本门槛测试不访问真实 ADB，摄像头能力由固定快照提供。
                concurrentCameraSupportedProvider('phone').overrideWith((ref) async => false),
              ],
              child: MaterialApp(
                locale: Locale(locale),
                theme: ThemeData(brightness: brightness),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: const [
                  AppLocalizationsDelegate(),
                  ...GlobalMaterialLocalizations.delegates,
                ],
                home: const Scaffold(
                  body: SizedBox(
                    width: 620,
                    height: 400,
                    child: Column(
                      children: [
                        Expanded(child: CameraPreviewView(deviceId: 'phone')),
                        MicrophoneControls(deviceId: 'phone'),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final start = find.widgetWithText(
            FilledButton,
            locale == 'zh' ? '开始预览' : 'Start preview',
          );
          expect(
            tester.widget<FilledButton>(start).onPressed != null,
            sdk >= 31,
          );
          final microphone = find.widgetWithText(
            FilledButton,
            locale == 'zh' ? '开启麦克风' : 'Start microphone',
          );
          expect(
            tester.widget<FilledButton>(microphone).onPressed != null,
            sdk >= 30,
          );
          expect(find.textContaining('API $sdk'), findsWidgets);
          expect(tester.takeException(), isNull);
        });
      }
      testWidgets('剪贴板页面进入不自动读取 $locale $brightness', (tester) async {
        final fake = AuxiliaryFake();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              captureSdkProvider('phone').overrideWith((ref) async => 31),
              captureHostSupportedProvider.overrideWithValue(true),
              deviceOnlineProvider('phone').overrideWith((ref) => true),
              auxiliaryBackendFactoryProvider.overrideWithValue((_, _) => fake),
            ],
            child: MaterialApp(
              locale: Locale(locale),
              theme: ThemeData(brightness: brightness),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizationsDelegate(),
                ...GlobalMaterialLocalizations.delegates,
              ],
              home: const Scaffold(
                body: SizedBox(
                  width: 620,
                  height: 500,
                  child: DeviceClipboardView(deviceId: 'phone'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(fake.starts, 0);
        await tester.tap(find.text(locale == 'zh' ? '开启读取' : 'Start reading'));
        await tester.pumpAndSettle();
        fake.texts.add('测试🙂');
        await tester.pump(const Duration(milliseconds: 150));
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.text('测试🙂'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        expect(fake.cancelled, true);
        await fake.texts.close();
      });
    }
  }
}
