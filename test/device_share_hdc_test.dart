import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:any_deck/core/adb/adb_result.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/device_share/device_share_auto_prepare.dart';
import 'package:any_deck/core/network/host_network_info.dart';
import 'package:any_deck/core/device_share/device_share_discovery.dart';
import 'package:any_deck/core/device_share/device_share_invitation.dart';
import 'package:any_deck/core/device_share/device_share_models.dart';
import 'package:any_deck/core/device_share/device_share_service.dart';
import 'package:any_deck/core/device_share/share_socket_reader.dart';
import 'package:any_deck/core/harmony/hdc_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_adb_service.dart';

AdbResult _ok(String value) =>
    AdbResult(exitCode: 0, stdout: value, stderr: '');

/// 模拟手机 USB 连接与 fport，真实回环 Socket 经过两端 AnyDeck 和 TLS。
class _Source extends HdcService {
  String id = 'usb';
  String serial = 'HarmonyDevice123';
  int port = 18710;
  ServerSocket? server;
  int removed = 0;
  Future<void> Function(Socket) respond = (socket) async {
    await for (final data in socket) {
      socket.add(data);
      await socket.flush();
    }
    socket.destroy();
  };

  @override
  Future<List<DiscoveredDevice>> listDevices() async => [
    DiscoveredDevice(
      id: id,
      status: 'device',
      isHarmony: true,
      transportId: '',
    ),
  ];

  @override
  Future<AdbResult> shell(
    String deviceId,
    String command, {
    Duration timeout = const Duration(seconds: 15),
  }) async => _ok(command.contains('persist.hdc.port') ? '$port' : serial);

  @override
  Future<AdbResult> run(
    List<String> args, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    expect(args.take(3), ['-t', 'usb', 'fport']);
    expect(args.last, 'tcp:18710');
    if (args[3] == 'rm') {
      expect(args[4], 'tcp:${server!.port}');
      await server!.close();
      removed++;
    } else {
      server = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        int.parse(args[3].split(':').last),
      );
      server!.listen(respond);
    }
    return _ok('');
  }
}

/// 接收端模拟系统 HDC，确保注册与注销使用同一个动态回环地址。
class _Receiver extends HdcService {
  Socket? socket;
  String? removed;
  bool reject = false;
  @override
  Future<AdbResult> run(
    List<String> args, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final id = sharedTargets.single;
    if (args.first == 'list') return _ok('$id TCP Connected phone hdc');
    expect(args.take(2), ['tconn', id]);
    if (args.last == '-remove') {
      removed = id;
      socket?.destroy();
    } else {
      if (reject) {
        return const AdbResult(exitCode: 1, stdout: '', stderr: 'failed');
      }
      socket = await Socket.connect('127.0.0.1', int.parse(id.split(':').last));
      socket!.add([1, 2, 3]);
      await socket!.flush();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    return _ok('');
  }
}

/// 独立 HDC Server，只向测试用端口发送 CLI 命令。
class _Cli extends HdcService {
  _Cli(this.endpoint, String path) : super(executable: path);
  final String endpoint;
  @override
  Future<AdbResult> run(
    List<String> args, {
    Duration timeout = const Duration(seconds: 15),
  }) => super.run(['-p', '-s', endpoint, ...args], timeout: timeout);
}

void main() {
  late _Source source;
  late _Receiver receiver;
  late DeviceShareService host, client;
  setUp(() {
    source = _Source();
    receiver = _Receiver();
    host = DeviceShareService(FakeAdbService(), hdc: source);
    client = DeviceShareService(FakeAdbService(), hdc: receiver);
  });
  tearDown(() async {
    await client.dispose();
    await host.dispose();
    await source.server?.close();
  });
  Future<DeviceShareInvitation> share() async => (await host.share(
    'usb',
    '鸿蒙手机',
    '127.0.0.1',
    isHarmony: true,
  )).invitation;

  test('鸿蒙分享码、历史、TLS 二进制和停止共享清理', () async {
    final port = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    final discoveryPort = port.port;
    port.close();
    await host.dispose();
    await client.dispose();
    host = DeviceShareService(
      FakeAdbService(),
      hdc: source,
      discovery: UdpDeviceShareDiscovery(
        port: discoveryPort,
        loopbackOnly: true,
      ),
    );
    client = DeviceShareService(
      FakeAdbService(),
      hdc: receiver,
      discovery: UdpDeviceShareDiscovery(
        port: discoveryPort,
        loopbackOnly: true,
      ),
    );
    final invitation = await share();
    final code = invitation.encode();
    expect(
      DeviceShareInvitation.parse(code).at('127.0.0.1', 1234).isHarmony,
      isTrue,
    );
    expect(
      SavedDeviceShare.fromJson(host.profiles.single.toJson()).isHarmony,
      isTrue,
    );
    await expectLater(
      client.join(code.replaceFirst('v=2', 'v=1')),
      throwsA(isA<SocketException>()),
    );
    expect(source.server, isNull);
    final joined = await client.join(code);
    expect(
      DeviceShareHistoryEntry.fromJson(client.history.single.toJson())
          .invitation
          .isHarmony,
      isTrue,
    );
    final data = Uint8List.fromList(List.generate(300000, (i) => i % 256));
    final reader = ShareSocketReader(receiver.socket!);
    receiver.socket!.add(data);
    expect(await reader.read(3), [1, 2, 3]);
    expect(await reader.read(data.length), data);
    await host.stopShare(invitation.fingerprint);
    expect(await reader.readChunk(), isNull);
    await joined.close();
    expect(receiver.removed, joined.deviceId);
    expect(receiver.sharedTargets, isEmpty);
    expect(source.removed, 1);
    await host.resumeShare(invitation.fingerprint);
    final again = await client.reconnect(invitation.fingerprint);
    expect(again.invitation.fingerprint, invitation.fingerprint);
    await again.close();
  });
  test('无线目标直接接入已连接的 IPv4 端口，未创建 USB 转发', () async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    final address = interfaces
        .expand((i) => i.addresses)
        .where((a) => !a.isLoopback)
        .firstOrNull;
    if (address == null) {
      markTestSkipped('没有可用的本机 IPv4 地址');
      return;
    }
    final server = await ServerSocket.bind(address, 0);
    addTearDown(server.close);
    server.listen((socket) {
      if (socket.remoteAddress.address != address.address) {
        socket.destroy();
        return;
      }
      source.respond(socket);
    });
    source.id = '${address.address}:${server.port}';
    final hosted = await host.share(
      source.id,
      '无线手机',
      address.address,
      isHarmony: true,
    );
    final joined = await client.join(hosted.invitation.encode());
    final reader = ShareSocketReader(receiver.socket!);
    expect(await reader.read(3), [1, 2, 3]);
    expect(source.server, isNull);
    await joined.close();
    await reader.cancel();
  }, skip: Platform.environment['ANYDECK_TEST_HDC'] != '1');
  test('缺少调试端口不启动共享，身份变化禁止恢复', () async {
    source.port = 0;
    await expectLater(share(), throwsStateError);
    expect(host.hosts, isEmpty);
    expect(host.profiles, isEmpty);
    source.port = 18710;
    final invitation = await share();
    await host.stopShare(invitation.fingerprint);
    source.serial = 'OtherDevice456';
    await expectLater(
      host.resumeShare(invitation.fingerprint),
      throwsStateError,
    );
    expect(host.hosts, isEmpty);
  });
  test('自动准备按鸿蒙序列号恢复，断开源设备及时撤销', () async {
    const network = HostNetworkInfo(
      verifiedWifiSsid: 'Home',
      isWifiAddress: true,
      address: HostNetworkAddress('en0', '127.0.0.1'),
    );
    final online = DeviceShareEnvironment(
      network: network,
      devices: await source.listDevices(),
    );
    await host.updateEnvironment(online);
    final share = await host.share(
      'usb',
      '手机',
      '127.0.0.1',
      isHarmony: true,
      wifiSsid: 'Home',
    );
    await host.updateEnvironment(
      const DeviceShareEnvironment(network: network, devices: []),
    );
    expect(share.closed, isTrue);
    await host.updateEnvironment(online);
    expect(
      host.hosts.single.invitation.fingerprint,
      share.invitation.fingerprint,
    );
    expect(host.hosts.single.invitation.expiresAt, share.invitation.expiresAt);
  });
  test('系统 HDC 拒绝连接时释放本地目标，不写入历史', () async {
    receiver.reject = true;
    await expectLater(client.join((await share()).encode()), throwsStateError);
    expect(receiver.sharedTargets, isEmpty);
    expect(receiver.removed, startsWith('127.0.0.1:'));
    expect(client.history, isEmpty);
  });
  test('真实 HDC CLI 经 AnyDeck 隧道列出目标并发送 shell 查询', () async {
    final dir = await Directory.systemTemp.createTemp('anydeck-hdc-');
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
    final cli = _Cli(
      endpoint,
      (await Process.run('which', ['hdc'])).stdout.toString().trim(),
    );
    final system = DeviceShareService(FakeAdbService(), hdc: cli);
    try {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      source.respond = _testDaemon;
      final joined = await system.join((await share()).encode());
      final id = joined.deviceId;
      expect(
        (await cli.run(['list', 'targets', '-v'])).stdout,
        contains('$id\t'),
      );
      final reply = await cli.run(['-t', id, 'shell', 'echo AnyDeck']);
      expect(reply.stdout.trim(), 'AnyDeck');
      final discovered = (await cli.listDevices()).singleWhere(
        (d) => d.id == id,
      );
      expect(discovered.isHarmony && discovered.isShared, isTrue);
      expect(discovered.model, 'AnyDeckPhone');
      await expectLater(
        system.share(id, '二次共享', '127.0.0.1', isHarmony: true),
        throwsStateError,
      );
      await joined.close();
      final targets = await cli.run(['list', 'targets', '-v']);
      expect(
        HdcService.parseConnectedTargetsWithStatus(targets.stdout),
        isNot(contains(id)),
      );
    } finally {
      await system.dispose();
      process.kill();
      await process.exitCode.timeout(const Duration(seconds: 4));
      await dir.delete(recursive: true);
    }
  }, skip: Platform.environment['ANYDECK_TEST_HDC'] != '1');
}

/// 最小 hdcd 测试替身，只返回固定名称与 echo 结果，不执行收到的命令。
Future<void> _testDaemon(Socket socket) async {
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
    for (final query in ['echo AnyDeck', 'param get const.product.name']) {
      var (meta, command) = await frame();
      while (meta[meta.length - 5] == 2) {
        (meta, command) = await frame();
      }
      expect(utf8.decode(command), contains(query));
      final channel = meta.sublist(0, meta.length - 7);
      final value = query.startsWith('echo') ? 'AnyDeck' : 'AnyDeckPhone';
      send([...channel, 16, 10, 24, 0, 32, 9], utf8.encode('$value\n'));
      send([...channel, 16, 2, 24, 0, 32, 9], [1]);
      await socket.flush();
    }
    while (await reader.readChunk() != null) {}
  } finally {
    socket.destroy();
  }
}
