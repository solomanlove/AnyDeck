// 使用独立通道验证 Windows 通知消息及回调契约，不连接真实通知中心。
import 'package:any_deck/core/notifications/mac_notification_bridge.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Windows 权限、普通通知、来件按钮、启动队列和清理均交给主引擎', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    const channel = MethodChannel('test/windows-notifications');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final bridge = MacNotificationBridge(channel: channel);
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      bridge.dispose();
      debugDefaultTargetPlatformOverride = null;
    });
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'getAuthorizationStatus' => 'authorized',
        'ready' => [
          {'notificationId': 'offer', 'notificationAction': 'open'},
        ],
        _ => true,
      };
    });
    expect(await bridge.getAuthorizationStatus(), 'authorized');
    expect(await bridge.requestAuthorization(), isTrue);
    expect(await bridge.showNotification(id: 'a', title: '<A&B>'), isTrue);
    expect(calls.last.arguments['title'], '<A&B>');
    expect(
      await bridge.showIncomingFileOffer(
        id: 'offer',
        title: '来件',
        body: '文件',
        acceptLabel: '接受',
        rejectLabel: '拒绝',
        payload: const {'offerToken': 't'},
      ),
      isTrue,
    );
    expect(calls.last.arguments['payload']['offerToken'], 't');
    expect((await bridge.ready()).single['notificationAction'], 'open');
    await bridge.removeNotification('a');
    await bridge.removeNotificationsWithPrefix('harmony_share_offer_');
    await bridge.removeAllNotifications();
    await bridge.openNotificationSettings();
    expect(calls.map((c) => c.method), [
      'getAuthorizationStatus',
      'requestAuthorization',
      'showNotification',
      'showIncomingFileOffer',
      'ready',
      'removeNotification',
      'removeNotificationsWithPrefix',
      'removeAllNotifications',
      'openNotificationSettings',
    ]);
  });
}
