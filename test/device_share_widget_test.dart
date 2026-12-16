import 'package:any_deck/core/device_share/device_share_service.dart';
import 'package:any_deck/core/device_share/device_share_store.dart';
import 'package:any_deck/core/device_share/joined_device_share.dart';
import 'package:any_deck/features/devices/widgets/device_share_dialog.dart';
import 'package:any_deck/features/devices/model/device_context_action.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_adb_service.dart';
import 'support/device_context_menu_fixture.dart';

/// 记录菜单操作实际关闭的会话，不能同时关闭同一手机的其他网络连接。
class _Joined extends Fake implements JoinedDeviceShare {
  _Joined(this.deviceId);
  @override
  final String deviceId;
  bool disconnected = false;
  @override
  Future<void> close() async {
    disconnected = true;
  }
}

class _Sharing extends DeviceShareService {
  _Sharing() : super(FakeAdbService(), store: MemoryDeviceShareStore());
  String? attemptedCode;
  @override
  final joins = <JoinedDeviceShare>[];
  @override
  Future<JoinedDeviceShare> join(String code) async {
    attemptedCode = code;
    throw const FormatException('Test expired invitation');
  }
}

void main() {
  testWidgets('鸿蒙共享设备右键断开只关闭当前共享会话', (tester) async {
    const id = '127.0.0.1:42881';
    const shared = RegisteredDevice(
      id: id,
      model: '共享鸿蒙手机',
      status: 'device',
      isHarmony: true,
      isOnline: true,
      connections: [id],
      product: 'anydeck_shared_device',
    );
    final service = _Sharing();
    final selected = _Joined(id);
    final other = _Joined('127.0.0.1:42882');
    service.joins.addAll([other, selected]);
    try {
      await withDeviceMenu(tester, (fixture) async {
        await fixture.openMenu(tester, shared);
        expect(find.text('断开共享设备'), findsOneWidget);
        expect(deviceMenuAction(DeviceContextAction.disconnect), findsNothing);
        await tester.tap(find.text('断开共享设备'));
        await tester.pumpAndSettle();
        expect(selected.disconnected, isTrue);
        expect(other.disconnected, isFalse);
      }, devices: [shared], sharing: service);
    } finally {
      service.joins.clear();
      final closing = service.dispose();
      await tester.pump();
      await closing;
    }
  });

  testWidgets('Android 与鸿蒙提供共享入口，iOS 隐藏入口', (tester) async {
    await withDeviceMenu(tester, (fixture) async {
      await fixture.openMenu(tester, deviceMenuAndroid);
      final action = deviceMenuAction(DeviceContextAction.share);
      expect(action, findsOneWidget);
      expect(
        tester.widget<PopupMenuItem<DeviceContextAction>>(action).enabled,
        isTrue,
      );
      await fixture.closeMenu(tester);
      await fixture.openMenu(tester, deviceMenuHarmony);
      expect(action, findsOneWidget);
      await fixture.closeMenu(tester);
      await fixture.openMenu(tester, deviceMenuIos);
      expect(action, findsNothing);
      await fixture.closeMenu(tester);
      await fixture.openMenu(tester, deviceMenuAndroid);
      await tester.tap(action);
      // 模态框打开期间底层设备保持 busy 动画，只推进转场，不等待动画清零。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        fixture.router.routeInformationProvider.value.uri.path,
        '/devices',
      );
      expect(find.byType(DeviceShareDialog), findsOneWidget);
      expect(find.text('设备甲').last, findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '开始共享'))
            .onPressed,
        isNull,
      );
      expect(find.text('未找到局域网地址，请连接网络后重新打开。'), findsOneWidget);
      expect(
        fixture.router.routeInformationProvider.value.uri.path,
        '/devices',
      );
      await tester.tap(find.text('关闭').last);
      await tester.pumpAndSettle();
    });
  });

  for (final (language, brightness) in [
    ('zh', Brightness.light),
    ('en', Brightness.dark),
  ]) {
    testWidgets('共享弹窗支持 $language、主题和错误恢复', (tester) async {
      final service = _Sharing();
      // 先由 fixture 释放 Riverpod 流订阅，再关闭 service 的广播控制器。
      try {
        await withDeviceMenu(
          tester,
          (fixture) async {
            final context = tester.element(
              find.byKey(const ValueKey('device-wall-device-a')),
            );
            // 使用真实本地化上下文打开接收入口，不启动网络或原生平台服务。
            showDialog<void>(
              context: context,
              builder: (_) => const DeviceShareDialog(),
            );
            await tester.pumpAndSettle();
            await tester.enterText(
              find.byType(TextField).last,
              'expired-share-code',
            );
            await tester.tap(
              find.widgetWithText(
                FilledButton,
                language == 'zh' ? '连接共享设备' : 'Connect shared device',
              ),
            );
            await tester.pumpAndSettle();
            expect(service.attemptedCode, 'expired-share-code');
            // 失败提示紧贴输入区，修改分享码后不保留上一次的错误。
            final error = find.textContaining(
              language == 'zh' ? '分享码格式不正确' : 'Invalid share code',
            );
            final field = find.byType(TextField).last;
            final join = find.widgetWithText(
              FilledButton,
              language == 'zh' ? '连接共享设备' : 'Connect shared device',
            );
            expect(error, findsOneWidget);
            expect(
              tester.getBottomLeft(field).dy,
              lessThan(tester.getTopLeft(error).dy),
            );
            expect(
              tester.getBottomLeft(error).dy,
              lessThan(tester.getTopLeft(join).dy),
            );
            expect(find.text('expired-share-code'), findsOneWidget);
            await tester.enterText(field, 'new-code');
            await tester.pumpAndSettle();
            expect(error, findsNothing);
            expect(find.byType(LinearProgressIndicator), findsNothing);
            expect(tester.takeException(), isNull);
            await tester.tap(find.text(language == 'zh' ? '关闭' : 'Close').last);
            await tester.pumpAndSettle();
          },
          language: language,
          brightness: brightness,
          sharing: service,
        );
      } finally {
        final closing = service.dispose();
        // close 的微任务属于 Widget test 的 FakeAsync，先推进后再等待完成。
        await tester.pump();
        await closing;
      }
    });
  }

  testWidgets('共享设备不显示手机无线调试连接操作', (tester) async {
    const shared = RegisteredDevice(
      id: '127.0.0.1:42345',
      model: '共享测试手机',
      status: 'device',
      isOnline: true,
      product: 'anydeck_shared_device',
    );
    await withDeviceMenu(tester, (fixture) async {
      expect(shared.hasWifiDebuggingConnection, isFalse);
      await fixture.openMenu(tester, shared);
      expect(deviceMenuAction(DeviceContextAction.wireless), findsNothing);
      expect(deviceMenuAction(DeviceContextAction.share), findsNothing);
      await fixture.closeMenu(tester);
      expect(find.text(shared.displayName), findsOneWidget);
    }, devices: [shared]);
  });
}
