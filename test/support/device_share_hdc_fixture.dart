import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:any_deck/core/adb/adb_result.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/device_share/share_socket_reader.dart';
import 'package:any_deck/core/harmony/hdc_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// 回环测试专用 hdcd 替身，仅响应固定查询并回显 fport 数据，不执行命令。
Future<void> serveHdcFixture(Socket socket, {int? devicePort}) async {
  // 分享侧模拟手机将 fport 转到本机另一条 hdcd 测试通道，接收侧只回显。
  Socket? forwarded;
  final reader = ShareSocketReader(socket);
  Future<(Uint8List, Uint8List)> frame() async {
    final header = ByteData.sublistView(await reader.read(11));
    expect(header.getUint16(0), 0x4857);
    return (
      await reader.read(header.getUint16(5)),
      await reader.read(header.getUint32(7)),
    );
  }

  void send(List<int> meta, List<int> data) {
    final header = ByteData(11)
      ..setUint16(0, 0x4857)
      ..setUint8(4, 1)
      ..setUint16(5, meta.length)
      ..setUint32(7, data.length);
    socket.add([...header.buffer.asUint8List(), ...meta, ...data]);
  }

  try {
    final (hello, body) = await frame();
    expect(ascii.decode(body.sublist(2, 10)), 'OHOS HDC');
    send(hello, [
      10,
      8,
      ...ascii.encode('OHOS HDC'),
      16,
      4,
      24,
      0,
      34,
      0,
      42,
      7,
      ...ascii.encode('AnyDeck'),
      50,
      11,
      ...ascii.encode('Ver: 2.0.0a'),
    ]);
    await socket.flush();
    // HDC 通道号为变长整数，当前测试命令使用 1 或 2 字节的命令号。
    while (true) {
      final (meta, data) = await frame();
      var end = 1;
      while (meta[end++] >= 128) {}
      final channel = meta.sublist(0, end);
      expect(meta[end], 16);
      final low = meta[end + 1];
      final code = low < 128 ? low : (low & 127) | (meta[end + 2] << 7);
      void reply(int command, List<int> payload) {
        send([
          ...channel,
          16,
          if (command >= 128) ...[
            128 | (command & 127),
            command >> 7,
          ] else
            command,
          24,
          0,
          32,
          9,
        ], payload);
      }

      switch (code) {
        case 2: // 关闭 Shell 通道的回执。
        case 12: // 唤醒设备侧转发任务，等待后续端点检查。
          continue;
        case 2506: // 释放已关闭的转发连接。
          forwarded?.destroy();
          continue;
        case 1001:
          final query = utf8.decode(data);
          expect(
            query,
            anyOf(
              contains('echo AnyDeck'),
              contains('param get const.product.name'),
              contains('param get ohos.boot.sn'),
              contains('param get persist.hdc.port'),
            ),
          );
          final value = switch (query) {
            _ when query.contains('echo AnyDeck') => 'AnyDeck',
            _ when query.contains('ohos.boot.sn') => 'HarmonyDevice123',
            _ when query.contains('persist.hdc.port') => '$devicePort',
            _ => 'AnyDeckPhone',
          };
          reply(10, utf8.encode('$value\n'));
          reply(2, [1]);
        case 2501: // 检查远端端点，前四字节为转发连接 ID。
          expect(
            ascii.decode(data.sublist(4), allowInvalid: true),
            contains('tcp:${devicePort ?? 18711}'),
          );
          reply(2502, [...data.take(4), 1]);
        case 2503: // 新转发连接就绪。
          if (devicePort != null) {
            final target = forwarded = await Socket.connect(
              InternetAddress.loopbackIPv4,
              devicePort,
              timeout: const Duration(seconds: 3),
            );
            target.listen((bytes) {
              reply(2505, [...data.take(4), ...bytes]);
            });
          }
          reply(2504, data.sublist(0, 4));
        case 2505: // 原样返回转发连接 ID 和二进制数据。
          if (devicePort == null) {
            reply(2505, data);
          } else {
            forwarded!.add(data.sublist(4));
            await forwarded.flush();
          }
        default:
          fail('未预期的 HDC 命令 $code');
      }
      await socket.flush();
    }
  } on SocketException {
    // 客户端注销本地目标后关闭设备通道。
  } finally {
    forwarded?.destroy();
    socket.destroy();
  }
}

/// 同机模拟两台电脑，各启动独立 HDC Server，分别使用自己的回环端口与锁目录。
class IsolatedHdc extends HdcService {
  IsolatedHdc._(this.endpoint, String path) : super(executable: path);
  final String endpoint;

  static Future<IsolatedHdc> startServer() async {
    final dir = await Directory.systemTemp.createTemp('anydeck-hdc-');
    addTearDown(() => dir.delete(recursive: true));
    final reservation = await ServerSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    final endpoint = '127.0.0.1:${reservation.port}';
    await reservation.close();
    final process = await Process.start(
      'hdc',
      ['-m', '-s', endpoint],
      environment: {'TMPDIR': '${dir.path}/'},
    );
    unawaited(process.stdout.drain<void>());
    unawaited(process.stderr.drain<void>());
    addTearDown(() async {
      process.kill();
      await process.exitCode.timeout(const Duration(seconds: 4));
    });
    final cli = IsolatedHdc._(
      endpoint,
      (await Process.run('which', ['hdc'])).stdout.toString().trim(),
    );
    for (var attempt = 0; attempt < 15; attempt++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final state = await cli.run([
        'list',
        'targets',
        '-v',
      ], timeout: const Duration(seconds: 2));
      if (state.isSuccess && state.stdout.contains('hdc')) return cli;
    }
    throw StateError('隔离 HDC Server 未就绪');
  }

  @override
  Future<AdbResult> run(
    List<String> args, {
    Duration timeout = const Duration(seconds: 15),
  }) => super.run(['-p', '-s', endpoint, ...args], timeout: timeout);
}

/// 将模拟 USB 设备号映射到测试用 TCP 目标，透传真实 shell 与 fport 命令。
class UsbHdcFixture extends HdcService {
  UsbHdcFixture(this.cli, this.target);
  final IsolatedHdc cli;
  final String target;
  @override
  Future<List<DiscoveredDevice>> listDevices() async => [
    for (final device in await cli.listDevices())
      if (device.id == target)
        const DiscoveredDevice(
          id: 'usb',
          status: 'device',
          isHarmony: true,
          transportId: '',
        ),
  ];

  @override
  Future<AdbResult> run(
    List<String> args, {
    Duration timeout = const Duration(seconds: 15),
  }) {
    expect(args.take(2), ['-t', 'usb']);
    return cli.run(['-t', target, ...args.skip(2)], timeout: timeout);
  }
}
