// Windows 的手机监听与剪贴板不得在切换设备时自动采集或显示 macOS 驱动入口。
import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/core/scrcpy/auxiliary_backend.dart';
import 'package:any_deck/core/scrcpy/device_capture_compatibility.dart';
import 'package:any_deck/core/virtual_camera/virtual_camera_controller.dart';
import 'package:any_deck/core/virtual_camera/virtual_camera_state.dart';
import 'package:any_deck/core/virtual_microphone/microphone_driver.dart';
import 'package:any_deck/features/apps/widgets/device_clipboard_view.dart';
import 'package:any_deck/features/apps/widgets/microphone_controls.dart';
import 'package:any_deck/features/control/controller/virtual_camera_source.dart';
import 'package:any_deck/features/control/widgets/virtual_camera_controls.dart';
import 'package:any_deck/features/control/widgets/virtual_microphone_controls.dart';
import 'package:any_deck/features/overview/settings/desktop_extension_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// 模拟未注册的 DirectShow 扩展，测试不会查询 Windows 注册表。
class _Camera extends VirtualCameraController {
  @override
  VirtualCameraState build() => const VirtualCameraState(
    supported: true,
    managementBlocker: 'virtualCameraNotInstalled',
  );
}

void main() {
  for (final language in ['zh', 'en']) {
    testWidgets('Windows 手机工具仅显示可用入口 $language', (tester) async {
      var started = false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            virtualCameraHostProvider.overrideWithValue(true),
            virtualCameraProvider.overrideWith(_Camera.new),
            micDriverProvider.overrideWith((_) async => MicDriver.unavailable),
            captureHostSupportedProvider.overrideWithValue(true),
            settingsCameraDeviceProvider.overrideWith((_) => 'phone'),
            cameraPhonesProvider.overrideWith(
              (_) => {
                'phone': const DiscoveredDevice(
                  id: 'phone',
                  status: 'device',
                  model: 'Test',
                ),
              },
            ),
            deviceOnlineProvider('phone').overrideWith((_) => true),
            captureSdkProvider('phone').overrideWith((_) async => 34),
            auxiliaryBackendFactoryProvider.overrideWithValue((_, _) {
              started = true;
              throw StateError('未经用户操作不应采集');
            }),
          ],
          child: MaterialApp(
            locale: Locale(language),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizationsDelegate(),
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: const Scaffold(
              body: Center(
                child: SizedBox(
                  width: 420,
                  child: SingleChildScrollView(
                    child: DesktopExtensionSettings(phoneToolsOnly: true),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(MicrophoneControls), findsOneWidget);
      expect(find.byType(DeviceClipboardView), findsOneWidget);
      expect(find.byType(VirtualCameraControls), findsOneWidget);
      expect(find.byType(VirtualMicrophoneControls), findsOneWidget);
      final labels = AppLocalizations(Locale(language));
      expect(find.text(labels.t('virtualCameraInstall')), findsNothing);
      expect(find.text(labels.t('micInstall')), findsNothing);
      expect(find.text(labels.t('shareBluetoothTitle')), findsOneWidget);
      expect(started, isFalse);
      expect(tester.takeException(), isNull);
    });
  }
}
