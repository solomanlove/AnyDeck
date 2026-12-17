import 'dart:convert';

import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/theme/app_icon.dart';
import 'package:any_deck/app/widget/app_asset_image.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/core/scrcpy/device_capture_compatibility.dart';
import 'package:any_deck/core/virtual_camera/virtual_camera_controller.dart';
import 'package:any_deck/features/apps/widgets/microphone_controls.dart';
import 'package:any_deck/features/devices/widgets/device_status_avatar.dart';
import 'package:any_deck/features/overview/settings/desktop_extension_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _wifi = 'adb-ABC-xyz (2)._adb-tls-connect._tcp';
const _tcp = '192.168.1.8:5555';

/// 模拟同一手机的多条连接，只有 USB 通道写入了品牌缓存。
class _Registry extends DeviceRegistryNotifier {
  @override
  List<RegisteredDevice> build() => const [
    RegisteredDevice(
      id: 'ABC',
      serial: 'ABC',
      status: 'device',
      isOnline: true,
      connections: ['ABC', _wifi, _tcp],
    ),
  ];
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('来源设备按物理身份显示品牌，切换后保留原始路由 $brightness', (tester) async {
      SharedPreferences.setMockInitialValues({
        'devices.overview.ABC': jsonEncode({'serial': 'ABC', 'brand': 'HONOR'}),
        'devices.overview.DEF': jsonEncode({'manufacturer': 'Samsung'}),
      });
      const phones = [
        DiscoveredDevice(id: 'ABC', status: 'device', model: 'PNM_AN10'),
        DiscoveredDevice(id: _wifi, status: 'device', model: 'PNM_AN10'),
        DiscoveredDevice(id: _tcp, status: 'device', model: 'PNM_AN10'),
        DiscoveredDevice(id: 'DEF', status: 'device', model: 'SM_F9710'),
        DiscoveredDevice(id: 'other', status: 'device'),
      ];
      final scope = ProviderContainer.test(
        overrides: [
          deviceRegistryProvider.overrideWith(_Registry.new),
          discoveredDevicesProvider.overrideWith((_) => Stream.value(phones)),
          virtualCameraHostProvider.overrideWithValue(false),
          captureHostSupportedProvider.overrideWithValue(false),
          for (final phone in phones) ...[
            deviceOnlineProvider(phone.id).overrideWith((_) => true),
            captureSdkProvider(phone.id).overrideWith((_) async => 31),
          ],
        ],
      );
      // 主窗口已持有注册表，菜单应只读缓存，不启动完整概览。
      scope.read(deviceRegistryProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: scope,
          child: MaterialApp(
            theme: ThemeData(brightness: brightness),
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
      final button = find.byKey(const ValueKey('desktop-extension-device'));
      String logo(Finder parent) => tester
          .widget<AppAssetImage>(
            find.descendant(of: parent, matching: find.byType(AppAssetImage)),
          )
          .assetName;
      await tester.tap(button);
      await tester.pumpAndSettle();
      final rows = find.byType(PopupMenuItem<String>);
      final avatars = tester.widgetList<DeviceStatusAvatar>(
        find.byType(DeviceStatusAvatar),
      );
      expect(avatars, hasLength(phones.length));
      expect(avatars.every((avatar) => !avatar.showStatusDot), isTrue);
      expect(
        [for (var i = 0; i < phones.length; i++) logo(rows.at(i))],
        [
          AppIcons.honor,
          AppIcons.honor,
          AppIcons.honor,
          AppIcons.samsung,
          AppIcons.androidDefaultAppIcon,
        ],
      );
      for (final phone in phones) {
        expect(scope.read(deviceOverviewProvider(phone.id).exists), isFalse);
      }
      await tester.tap(rows.at(1));
      await tester.pumpAndSettle();
      expect(logo(button), AppIcons.honor);
      expect(find.text('Wi-Fi'), findsOneWidget);
      expect(
        tester
            .widget<MicrophoneControls>(find.byType(MicrophoneControls))
            .deviceId,
        _wifi,
      );
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(rows.at(3));
      await tester.pumpAndSettle();
      expect(logo(button), AppIcons.samsung);
      expect(find.text('USB'), findsOneWidget);
    });
  }
}
