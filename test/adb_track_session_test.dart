import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:any_deck/core/adb/adb_track_session.dart';
import 'package:flutter_test/flutter_test.dart';

/// 回环 Socket 验证实际请求、字节分帧和关闭行为，绝不占用 5037。
void main() {
  test('真实 Socket 处理拆包、多字节和空帧，空闲关闭可完成', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final session = AdbTrackSession(
      environment: {'ADB_SERVER_SOCKET': 'tcp:${server.port}'},
    );
    final received = <String>[];
    final ready = Completer<void>();
    final peer = server.first;
    final result = session.listen((data) {
      received.add(data);
      if (received.length == 2) ready.complete();
    });
    final socket = await peer;
    addTearDown(socket.destroy);
    final request = Completer<void>();
    var bytes = <int>[];
    socket.listen((chunk) {
      bytes.addAll(chunk);
      if (bytes.length == 24) request.complete();
    });
    await request.future.timeout(const Duration(seconds: 2));
    expect(ascii.decode(bytes), '0014host:track-devices-l');
    const device = '手机\tdevice transport_id:1\n';
    final payload = utf8.encode(device);
    socket.add(
      ascii.encode('OKAY${payload.length.toRadixString(16).padLeft(4, '0')}'),
    );
    socket.add(payload.take(1).toList());
    await socket.flush();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    socket.add([...payload.skip(1), ...ascii.encode('0000')]);
    await ready.future.timeout(const Duration(seconds: 2));
    expect(received, [device, '']);
    session.close();
    await result.timeout(const Duration(seconds: 2));
  });
}
