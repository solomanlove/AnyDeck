// 临时目录和独立 D-Bus 只服务于本组测试，不触碰真实桌面。
import 'dart:async';
import 'dart:io';

import 'package:any_deck/app/settings/linux_autostart.dart';
import 'package:any_deck/core/notifications/linux_notifications.dart';
import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';

const _name = 'org.freedesktop.Notifications';

/// 记录线上消息签名和内容，并按桌面协议回传按钮事件。
class _Notifications extends DBusObject {
  _Notifications() : super(DBusObjectPath('/org/freedesktop/Notifications'));

  bool actions = true;
  final messages = <DBusMethodCall>[];
  final closed = <int>[];

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    switch (call.name) {
      case 'GetCapabilities':
        return DBusMethodSuccessResponse([
          DBusArray.string(['body-markup', if (actions) 'actions']),
        ]);
      case 'Notify':
        messages.add(call);
        return DBusMethodSuccessResponse([const DBusUint32(87)]);
      case 'CloseNotification':
        closed.add(call.values.single.asUint32());
        return DBusMethodSuccessResponse();
      default:
        return DBusMethodErrorResponse.unknownMethod();
    }
  }
}

void main() {
  test('登录项使用带空格的绝对路径，注册和移除均可重复', () async {
    final root = await Directory.systemTemp.createTemp('anydeck-xdg');
    addTearDown(() => root.delete(recursive: true));
    final entry = File('${root.path}/autostart/anydeck.desktop');
    final service = LinuxAutostart(root.path, r'/tmp/My $App %U.AppImage');
    expect(await service.status(), 'disabled');
    expect(await entry.exists(), isFalse);
    expect(await service.setEnabled(true), isTrue);
    expect(await service.setEnabled(true), isTrue);
    expect(
      await entry.readAsLines(),
      contains(r'Exec="/tmp/My \\$App %%U.AppImage"'),
    );
    expect(await service.status(), 'enabled');
    await entry.writeAsString('Hidden=true\n', mode: FileMode.append);
    expect(await service.status(), 'disabled');
    expect(await service.setEnabled(false), isTrue);
    expect(await service.setEnabled(false), isTrue);
    expect(await entry.exists(), isFalse);
  });

  test('拒绝换行注入、用户登录项和同名符号链接', () async {
    final root = await Directory.systemTemp.createTemp('anydeck-owned');
    addTearDown(() => root.delete(recursive: true));
    final service = LinuxAutostart(root.path, '/opt/anydeck');
    final entry = File('${root.path}/autostart/anydeck.desktop');
    expect(
      await LinuxAutostart(root.path, '/a\nExec=b').setEnabled(true),
      isFalse,
    );
    await entry.create(recursive: true);
    await entry.writeAsString('用户条目');
    expect(await service.setEnabled(true), isFalse);
    expect(await service.setEnabled(false), isFalse);
    final original = await entry.rename('${root.path}/custom');
    await Link(entry.path).create(original.path);
    expect(await service.setEnabled(true), isFalse);
    expect(await original.readAsString(), '用户条目');
  });

  test('打开和关闭页面无需初始化桌面通知服务', () async {
    final bridge = LinuxNotifications((_) => fail('没有发送通知'));
    await bridge.removeWhere((_) => true);
    await bridge.dispose();
  });

  test('独立通知总线验证正文转义、替换、操作回传、按前缀移除和缺少按钮时回退', () async {
    final server = DBusServer();
    addTearDown(server.close);
    final address = await server.listenAddress(
      DBusAddress.unix(dir: Directory.systemTemp),
    );
    // dbus 包只在 Linux 自动读取 Unix UID，macOS 测试显式传入本用户 UID。
    final uid = Platform.isMacOS
        ? (await Process.run('id', ['-u'])).stdout.toString().trim()
        : null;
    DBusClient client() =>
        DBusClient(address, authClient: DBusAuthClient(uid: uid));
    final desktop = client();
    addTearDown(desktop.close);
    final service = _Notifications();
    await desktop.registerObject(service);
    await desktop.requestName(_name);
    final event = Completer<Map<String, dynamic>>();
    final bridge = LinuxNotifications(event.complete, client: client());
    addTearDown(bridge.dispose);
    expect(await bridge.available(), isTrue);
    expect(
      await bridge.show(id: 'offer-1', title: 'AnyDeck', body: '<b>&'),
      isTrue,
    );
    final first = service.messages.single;
    expect(first.signature.value, 'susssasa{sv}i');
    expect(first.values[4].asString(), '&lt;b&gt;&amp;');
    Future<bool> offer() => bridge.show(
      id: 'offer-1',
      title: '文件',
      body: '内容',
      accept: '接收',
      reject: '拒绝',
      payload: {'offerToken': 'abc'},
    );
    expect(await offer(), isTrue);
    expect(service.messages.last.values[1].asUint32(), 87);
    await service.emitSignal(_name, 'ActionInvoked', [
      const DBusUint32(87),
      const DBusString('accept'),
    ]);
    expect(await event.future.timeout(const Duration(seconds: 3)), {
      'notificationId': 'offer-1',
      'notificationAction': 'accept',
      'offerToken': 'abc',
    });
    await bridge.removeWhere((id) => id.startsWith('unrelated'));
    expect(service.closed, isEmpty);
    await bridge.removeWhere((id) => id.startsWith('offer-'));
    expect(service.closed, [87]);
    service.actions = false;
    expect(await offer(), isFalse);
    expect(service.messages, hasLength(2));
  });
}
