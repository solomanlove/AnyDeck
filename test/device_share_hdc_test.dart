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
import 'support/device_share_hdc_fixture.dart';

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
  test('真实 HDC CLI 经共享隧道执行端口转发、并发 shell 与设备发现', () async {
    final cli = await IsolatedHdc.startServer();
    final sender = await IsolatedHdc.startServer();
    final device = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(device.close);
    device.listen(serveHdcFixture);
    final usb = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(usb.close);
    usb.listen((socket) => serveHdcFixture(socket, devicePort: device.port));
    final target = '127.0.0.1:${usb.port}';
    expect((await sender.connectWireless(target)).isSuccess, isTrue);
    await host.dispose();
    host = DeviceShareService(
      FakeAdbService(),
      hdc: UsbHdcFixture(sender, target),
    );
    final system = DeviceShareService(FakeAdbService(), hdc: cli);
    try {
      final joined = await system.join((await share()).encode());
      final id = joined.deviceId;
      expect(
        (await cli.run(['list', 'targets', '-v'])).stdout,
        contains('$id\t'),
      );
      final remote = 'tcp:${device.port}';
      expect((await sender.listForwards(target)).stdout, contains(remote));
      await _verifyForwardAndShell(cli, id);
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
      await host.dispose();
      final remaining = await sender.listForwards(target);
      expect(remaining.isSuccess, isTrue, reason: remaining.message);
      expect(remaining.stdout, isNot(contains(remote)));
      final targets = await cli.run(['list', 'targets', '-v']);
      expect(targets.isSuccess, isTrue, reason: targets.message);
      expect(
        HdcService.parseConnectedTargetsWithStatus(targets.stdout),
        isNot(contains(id)),
      );
    } finally {
      await system.dispose();
      await host.dispose();
      await sender.disconnectWireless(target);
    }
  }, skip: Platform.environment['ANYDECK_TEST_HDC'] != '1');
}

/// 真实接收端 HDC 负责创建、转发和删除本地规则，设备替身只回显数据。
Future<void> _verifyForwardAndShell(IsolatedHdc cli, String id) async {
  final reservation = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = reservation.port;
  await reservation.close();
  const remote = 'tcp:18711';
  final forward = await cli.forward(id, port, remote);
  expect(forward.isSuccess, isTrue, reason: forward.message);
  Socket? socket;
  try {
    expect((await cli.listForwards(id)).stdout, contains('tcp:$port $remote'));
    socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      port,
      timeout: const Duration(seconds: 3),
    );
    final reader = ShareSocketReader(socket);
    final data = Uint8List.fromList(
      List.generate(300000, (i) => (i * 7) % 256),
    );
    socket.add(data);
    await socket.flush();
    final echoed = reader.read(data.length).timeout(const Duration(seconds: 5));
    final reply = await cli.run(['-t', id, 'shell', 'echo AnyDeck']);
    expect(reply.stdout.trim(), 'AnyDeck');
    expect(await echoed, data);
    socket.add([0, 255, 1]);
    expect(await reader.read(3).timeout(const Duration(seconds: 3)), [
      0,
      255,
      1,
    ]);
  } finally {
    socket?.destroy();
    final removed = await cli.removeForward(id, port, remote);
    expect(removed.isSuccess, isTrue, reason: removed.message);
  }
  final remaining = await cli.listForwards(id);
  expect(remaining.isSuccess, isTrue, reason: remaining.message);
  expect(remaining.stdout, isNot(contains('tcp:$port $remote')));
}
