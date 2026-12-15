import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../device_share/share_socket_reader.dart';

/// 一次 ADB Server 订阅。由宿主直接持有 Socket，强退也不会遗留 CLI。
class AdbTrackSession {
  AdbTrackSession({this.environment});
  final Map<String, String>? environment;
  Socket? _socket;
  bool _closed = false;
  static const _timeout = Duration(seconds: 5);

  /// 与 adb CLI 使用同一服务端，无法识别的端点交给上层 CLI 快照降级。
  Future<Socket> _open() {
    final env = environment ?? Platform.environment;
    final server = env['ADB_SERVER_SOCKET'];
    var host = env['ANDROID_ADB_SERVER_ADDRESS'] ?? '127.0.0.1';
    var port = env['ANDROID_ADB_SERVER_PORT'] ?? '5037';
    if (server != null) {
      if (server.startsWith('localfilesystem:')) {
        return Socket.connect(
          InternetAddress(server.substring(16), type: InternetAddressType.unix),
          0,
          timeout: _timeout,
        );
      }
      final match = RegExp(r'^tcp:(?:(.+):)?(\d+)$').firstMatch(server);
      if (match == null) throw const FormatException('ADB_SERVER_SOCKET');
      host = match[1] ?? '127.0.0.1';
      port = match[2]!;
    }
    return Socket.connect(
      host.replaceAll(RegExp(r'^\[|\]$'), ''),
      int.parse(port),
      timeout: _timeout,
    );
  }

  Future<void> listen(void Function(String) publish) async {
    final socket = await _open();
    if (_closed) {
      socket.destroy();
      return;
    }
    _socket = socket;
    final reader = ShareSocketReader(socket);
    try {
      socket.add(ascii.encode('0014host:track-devices-l'));
      await socket.flush().timeout(_timeout);
      if (ascii.decode(await reader.read(4).timeout(_timeout)) != 'OKAY') {
        throw const SocketException('ADB track-devices-l rejected');
      }
      // 空闲时允许无限等待事件，首帧和已开始的负载必须有界。
      var first = true;
      while (!_closed) {
        final header = reader.read(4);
        final prefix = ascii.decode(
          await (first ? header.timeout(_timeout) : header),
        );
        if (!RegExp(r'^[0-9a-fA-F]{4}$').hasMatch(prefix)) {
          throw const FormatException('ADB frame length');
        }
        final bytes = await reader
            .read(int.parse(prefix, radix: 16))
            .timeout(_timeout);
        first = false;
        if (!_closed) publish(utf8.decode(bytes, allowMalformed: true));
      }
    } on SocketException {
      if (!_closed) rethrow;
    } finally {
      close();
      await reader.cancel();
    }
  }

  void close() {
    _closed = true;
    _socket?.destroy();
    _socket = null;
  }
}
