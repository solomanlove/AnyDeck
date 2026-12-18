import 'dart:convert';
import 'dart:io';

import 'package:any_deck/core/airplay/airplay_server_state.dart';
import 'package:any_deck/core/ios/ios_connection_type.dart';
import 'package:any_deck/features/devices/model/device_context_action.dart';
import 'package:any_deck/features/devices/widgets/device_wall_phone.dart';
import 'package:any_deck/features/overview/controller/device_tabs_controller.dart';
import 'package:any_deck/features/overview/model/platform_distribution_type.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/device_context_menu_fixture.dart';

/// 从设备墙验证投屏子窗口与主窗口设备工作区各自的入口和目标。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const windows = MethodChannel('mixin.one/desktop_multi_window');
  const channels = MethodChannel('mixin.one/desktop_multi_window/channels');
  final created = <Map<String, dynamic>>[];
  var showCount = 0;
  const airplay = AirPlaySessionData(
    id: 1,
    serverName: 'AnyDeck',
    rtspPort: 0,
    videoPort: 0,
    status: AirPlayServerStatus.mirroring,
  );
  final wifiIos = deviceMenuIos.copyWith(
    iosConnectionTypes: {IosConnectionType.network},
  );

  setUp(() {
    created.clear();
    showCount = 0;
    messenger.setMockMethodCallHandler(windows, (call) async {
      // 已接收的 AirPlay 会话会自动开窗，点击卡片应再次显示同一窗口。
      if (call.method == 'getAllWindows') {
        return [
          for (final window in created)
            {'windowId': 'mirror-test', 'windowArgument': jsonEncode(window)},
        ];
      }
      if (call.method == 'window_show') showCount++;
      if (call.method == 'createWindow') {
        final args = (call.arguments as Map)['arguments'] as String;
        created.add(jsonDecode(args) as Map<String, dynamic>);
        return 'mirror-test';
      }
      return null;
    });
    // 确认测试窗口已就绪，让 AirPlay 的切源和显示流程完整结束。
    messenger.setMockMethodCallHandler(channels, (call) async => true);
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(windows, null);
    messenger.setMockMethodCallHandler(channels, null);
  });

  for (final (device, session) in [
    (deviceMenuTarget, null),
    (wifiIos, airplay),
    (null, airplay),
  ]) {
    final deviceId = device?.id ?? 'airplay-${airplay.id}';
    testWidgets('点击 $deviceId 卡片的投屏按钮打开对应窗口并留在设备管理', (tester) async {
      await withDeviceMenu(
        tester,
        (fixture) async {
          final card = find.byKey(ValueKey('device-wall-$deviceId'));
          final button = find.descendant(of: card, matching: find.text('投屏'));
          final previousShows = showCount;
          expect(created, hasLength(session == null ? 0 : 1));
          await tester.tap(button);
          await tester.pumpAndSettle();
          expect(created, hasLength(1));
          if (session != null) expect(showCount, greaterThan(previousShows));
          expect(created.single['type'], 'mirror');
          expect(created.single['deviceId'], deviceId);
          expect(created.single['airplayHandle'], session?.id);
          expect(
            fixture.router.routeInformationProvider.value.uri.path,
            '/devices',
          );
          expect(tester.takeException(), isNull);
        },
        devices: [deviceMenuAndroid, ?device],
        airplay: session,
      );
    });
  }

  for (final width in [480.0, 1200.0]) {
    testWidgets('设备墙 $width 下 AirPlay 与普通投屏按钮等宽等高，文字完整单行', (tester) async {
      await withDeviceMenu(
        tester,
        (fixture) async {
          final guide = find.widgetWithText(OutlinedButton, 'AirPlay 投屏');
          final mirror = find.widgetWithText(OutlinedButton, '投屏');
          final label = find.text('AirPlay 投屏');
          // 检查实际排版，避免仅限制行数后截掉最后一个字。
          final paragraph = tester.renderObject<RenderParagraph>(label);
          final boxes = paragraph.getBoxesForSelection(
            TextSelection(
              baseOffset: 0,
              extentOffset: paragraph.text.toPlainText().length,
            ),
          );
          expect(boxes.map((box) => box.top).toSet(), hasLength(1));
          expect(paragraph.didExceedMaxLines, isFalse);
          expect(tester.getSize(guide), tester.getSize(mirror));
          expect(tester.getSize(guide).height, 40);
          expect(tester.takeException(), isNull);
        },
        devices: [wifiIos, deviceMenuAndroid],
        windowSize: Size(width, 900),
        brightness: width == 480 ? Brightness.dark : Brightness.light,
      );
    });
  }

  testWidgets('设备墙极窄时保留 AirPlay 图标、完整提示和投屏引导', (tester) async {
    await withDeviceMenu(
      tester,
      (fixture) async {
        final guide = find.byTooltip('AirPlay 投屏');
        expect(
          find.descendant(
            of: guide,
            matching: find.byIcon(Icons.airplay_rounded),
          ),
          findsOneWidget,
        );
        await tester.tap(guide);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(created, isEmpty);
        expect(tester.takeException(), isNull);
      },
      devices: [wifiIos],
      windowSize: const Size(320, 900),
    );
  });

  for (final view in ['wall', 'row']) {
    testWidgets('$view 纯 Wi-Fi iPhone 引导从手机发起 AirPlay，支持进入投屏接收', (
      tester,
    ) async {
      await withDeviceMenu(tester, (fixture) async {
        if (view == 'row') {
          await tester.tap(find.byKey(const Key('deviceView-list')));
          await tester.pumpAndSettle();
        }
        final entry = find.byKey(ValueKey('device-$view-${wifiIos.id}'));
        final button = find.descendant(
          of: entry,
          matching: find.text('AirPlay 投屏'),
        );
        expect(
          find.descendant(of: entry, matching: find.text('投屏')),
          findsNothing,
        );
        expect(button, findsOneWidget);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(created, isEmpty);
        expect(
          fixture.router.routeInformationProvider.value.uri.path,
          '/devices',
        );
        if (!Platform.isMacOS) {
          expect(find.textContaining('仅支持 macOS'), findsOneWidget);
          expect(find.widgetWithText(FilledButton, '投屏接收'), findsNothing);
          return;
        }
        expect(find.textContaining('屏幕镜像'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, '投屏接收'));
        await tester.pumpAndSettle();
        expect(
          fixture.router.routeInformationProvider.value.uri.path,
          '/receivers',
        );
        expect(tester.takeException(), isNull);
      }, devices: [wifiIos]);
    });
  }

  testWidgets('英文暗色窄窗从更多菜单提示选择已发布的 AirPlay 名称', (tester) async {
    await withDeviceMenu(
      tester,
      (fixture) async {
        await fixture.openMenu(tester, wifiIos);
        expect(deviceMenuAction(DeviceContextAction.mirror), findsNothing);
        final guide = deviceMenuAction(DeviceContextAction.airplayGuide);
        expect(
          find.descendant(of: guide, matching: find.text('AirPlay')),
          findsOneWidget,
        );
        await tester.tap(guide);
        await tester.pumpAndSettle();
        if (Platform.isMacOS) {
          expect(find.textContaining('Screen Mirroring'), findsOneWidget);
          expect(find.textContaining('Study Mac (2)'), findsOneWidget);
        } else {
          expect(find.textContaining('macOS only'), findsOneWidget);
        }
        expect(created, isEmpty);
        expect(tester.takeException(), isNull);
      },
      devices: [wifiIos],
      airplay: airplay.copyWith(
        status: AirPlayServerStatus.idle,
        serverName: 'Study Mac (2)',
      ),
      language: 'en',
      brightness: Brightness.dark,
      windowSize: const Size(480, 720),
    );
  });

  testWidgets('AirPlay 广播重名确认前不展示尚未发布的名称', (tester) async {
    await withDeviceMenu(
      tester,
      (fixture) async {
        await tester.tap(find.text('AirPlay 投屏'));
        await tester.pumpAndSettle();
        expect(find.textContaining('待确认名称'), findsNothing);
        if (Platform.isMacOS) {
          expect(find.textContaining('投屏名称确认后'), findsOneWidget);
        }
        await tester.tap(find.widgetWithText(TextButton, '关闭'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(created, isEmpty);
      },
      devices: [wifiIos],
      airplay: airplay.copyWith(
        status: AirPlayServerStatus.idle,
        serverName: '待确认名称',
        isPublished: false,
      ),
    );
  });

  testWidgets('iPhone 插拔 USB 时切换投屏入口，未知通道不显示 AirPlay 引导', (tester) async {
    await withDeviceMenu(tester, (fixture) async {
      for (final types in [
        {IosConnectionType.usb},
        {IosConnectionType.usb, IosConnectionType.network},
        {IosConnectionType.network},
        <IosConnectionType>{},
      ]) {
        fixture.registry.state = [wifiIos.copyWith(iosConnectionTypes: types)];
        await tester.pumpAndSettle();
        final guide =
            types.length == 1 && types.contains(IosConnectionType.network);
        expect(find.text('AirPlay 投屏'), guide ? findsOneWidget : findsNothing);
        expect(find.text('投屏'), guide ? findsNothing : findsOneWidget);
      }
    }, devices: [wifiIos]);
  });

  testWidgets('设备墙和列表使用当前系统排序后的首个可用标签', (tester) async {
    await withDeviceMenu(tester, (fixture) async {
      final tabs = fixture.container.read(
        deviceTabsProvider(PlatformDistributionType.harmony).notifier,
      );
      await tabs.reorder(2, 0);
      await tabs.setVisible(0, false);
      for (final list in [false, true]) {
        if (list) {
          await tester.tap(find.byKey(const Key('deviceView-list')));
          await tester.pumpAndSettle();
        }
        final entry = find.byKey(
          ValueKey('device-${list ? 'row' : 'wall'}-${deviceMenuHarmony.id}'),
        );
        await tester.tap(
          find.descendant(
            of: entry,
            matching: find.text(deviceMenuHarmony.displayName),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          fixture.router.routeInformationProvider.value.uri.path,
          '/devices/${deviceMenuHarmony.id}/apps',
        );
        fixture.router.go('/devices');
        await tester.pumpAndSettle();
      }
    }, devices: [deviceMenuHarmony]);
  });

  for (final device in [deviceMenuTarget, deviceMenuHarmony, wifiIos]) {
    testWidgets('点击 ${device.id} 的预览或名称进入工作区', (tester) async {
      final language = device.isHarmony ? 'en' : 'zh';
      final workspaceLabel = language == 'zh' ? '进入工作区' : 'Open workspace';
      await withDeviceMenu(
        tester,
        (fixture) async {
          final card = find.byKey(ValueKey('device-wall-${device.id}'));
          final phone = find.descendant(
            of: card,
            matching: find.byType(DeviceWallPhone),
          );
          expect(
            tester.widget<DeviceWallPhone>(phone).semanticLabel,
            '$workspaceLabel ${device.displayName}',
          );
          final name = find.descendant(
            of: card,
            matching: find.text(device.displayName),
          );
          for (final target in [phone, name]) {
            await tester.tap(target);
            await tester.pumpAndSettle();
            expect(
              fixture.router.routeInformationProvider.value.uri.path,
              '/devices/${device.id}/overview',
            );
            expect(created, isEmpty);
            fixture.router.go('/devices');
            await tester.pumpAndSettle();
          }
          expect(tester.takeException(), isNull);
        },
        devices: [deviceMenuAndroid, device],
        language: language,
      );
    });
  }
}
