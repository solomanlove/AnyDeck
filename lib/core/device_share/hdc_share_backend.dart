import 'dart:async';
import 'dart:io';

import '../harmony/hdc_service.dart';
import 'device_share_backend.dart';
import 'share_socket_reader.dart';

/// 转发已授权设备的 hdcd 数据流。接收端不能指定分享端的目标或端口。
class HdcShareBackend implements DeviceShareBackend {
  HdcShareBackend(this.hdc, this.deviceId, this.serial, this.name);

  final HdcService hdc;
  final String deviceId, serial;
  @override
  final String name;
  @override
  String get transportId => '';

  /// USB 只复用设备已开启的调试监听，不自动开启对外 TCP 服务。
  Future<int> _port() async {
    if (deviceId.contains(':')) {
      final parts = deviceId.split(':');
      final address = InternetAddress.tryParse(parts.first);
      final port = int.tryParse(parts.last) ?? 0;
      if (parts.length == 2 &&
          address?.type == InternetAddressType.IPv4 &&
          !address!.isLoopback &&
          port > 0 &&
          port <= 65535) {
        return port;
      }
    } else {
      final result = await hdc.shell(
        deviceId,
        'param get persist.hdc.port',
        timeout: const Duration(seconds: 4),
      );
      final port = int.tryParse(result.stdout.trim()) ?? 0;
      if (result.isSuccess && port > 0 && port <= 65535) return port;
    }
    throw StateError('deviceShareHdcPort');
  }

  @override
  Future<void> prepare() async {
    await _port();
  }

  /// 仅在 TLS 认证后创建转发，离线、过期和连接失败均释放本次规则。
  Future<void> run(Socket remote, ShareSocketReader reader) async {
    if (await hdc.getDeviceSerial(deviceId) != serial) {
      throw StateError('Shared source identity changed');
    }
    final port = await _port();
    int? forwarded;
    Socket? local;
    try {
      if (!deviceId.contains(':')) {
        final reservation = await ServerSocket.bind(
          InternetAddress.loopbackIPv4,
          0,
        );
        final candidate = reservation.port;
        await reservation.close();
        final result = await hdc.forward(deviceId, candidate, 'tcp:$port');
        if (!result.isSuccess) {
          throw const SocketException('HDC forward failed');
        }
        forwarded = candidate;
      }
      local = await Socket.connect(
        forwarded == null ? deviceId.split(':').first : '127.0.0.1',
        forwarded ?? port,
        timeout: const Duration(seconds: 5),
      );
      await relayHdc(local, remote, reader);
    } finally {
      local?.destroy();
      if (forwarded != null) {
        await hdc.removeForward(deviceId, forwarded, 'tcp:$port');
      }
    }
  }
}

/// 两端均按原始字节转发，保留握手预读数据，每次 flush 后再读取下一块。
Future<void> relayHdc(
  Socket local,
  Socket remote,
  ShareSocketReader reader,
) async {
  local.setOption(SocketOption.tcpNoDelay, true);
  final input = ShareSocketReader(local);
  Future<void> pump(ShareSocketReader source, Socket destination) async {
    while (true) {
      final bytes = await source.readChunk(65536);
      if (bytes == null) return;
      destination.add(bytes);
      await destination.flush();
    }
  }

  try {
    await Future.any([pump(input, remote), pump(reader, local)]);
  } finally {
    local.destroy();
    remote.destroy();
    unawaited(input.cancel());
  }
}
