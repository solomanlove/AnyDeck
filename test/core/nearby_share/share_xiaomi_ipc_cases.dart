part of 'share_batch_sessions_test.dart';

/// 新旧 Core 的小米协议门控及跨进程实例 ID；通过真实 JSONL 边界检查。
void _xiaomiIpcCases() {
  final local = InternetAddress.loopbackIPv4;
  final peer = InternetAddress('127.0.0.2');
  final batch = ShareBatchRequest([
    const ShareBatchFile('/synthetic/fixture', 17),
  ]);
  final broadcast = InternetAddress('127.255.255.255');

  test('旧 Core 即使收到显式小米目标也不启动发送', () async {
    var launched = false;
    final client = ShareBatchClient(
      probe: () async => XiaomiShareSupport.unavailable,
      launch: () async {
        launched = true;
        return _Process();
      },
    );
    await expectLater(
      client.send(
        request: batch,
        local: local,
        peer: peer,
        port: 49800,
        protocol: ShareTransferProtocol.xiaomi,
      ),
      throwsFormatException,
    );
    expect(launched, isFalse);
  });

  test('旧 Core 发出意外小米设备和来件时不展示设备、不允许确认', () async {
    final process = _Process();
    final session = ShareBatchReceiveSession(
      process,
      directory: '/synthetic/received',
    );
    final delivered = <Map<String, dynamic>>[];
    final done = expectLater(
      session.events.forEach(delivered.add),
      throwsFormatException,
    );
    process.emit({
      'event': 'device',
      'ip': peer.address,
      'port': 50001,
      'protocol': 'xiaomi',
      'name': 'Test phone',
    });
    process.emit({
      'event': 'incoming_batch',
      'ip': peer.address,
      'file_count': 1,
      'total_bytes': 17,
      'protocol': 'xiaomi',
    });
    await done;
    session.decide(true);
    expect(delivered, isEmpty);
    expect(process.written, isEmpty);
    await session.stop();
  });

  test('仅接收的小米能力使用匿名实例并等待确认，保留来件名称公告并拦下显式发送', () async {
    final folder = await Directory.systemTemp.createTemp('xiaomi-receive-only-');
    addTearDown(() => folder.delete(recursive: true));
    final process = _Process();
    var launches = 0;
    final client = ShareBatchClient(
      probe: () async => XiaomiShareSupport.receiveOnly,
      launch: () async { launches++; return process; },
    );
    await expectLater(client.send(request: batch, local: local, peer: peer, port: 50001,
        protocol: ShareTransferProtocol.xiaomi), throwsFormatException);
    expect(launches, 0);
    final receiver = await client.receive(local: local, broadcast: broadcast,
        output: Directory('${folder.path}/output'));
    expect(jsonDecode(utf8.decode(process.written))['local_instance_id'], matches(RegExp(r'^[0-9A-F]{8}$')));
    final events = <String>[];
    final done = receiver.events.forEach((event) {
      events.add(event['event'] as String);
      if (event['event'] == 'incoming_batch') receiver.decide(false);
    });
    process.emit({'event': 'device', 'protocol': 'xiaomi', 'ip': peer.address, 'port': 50001, 'name': 'Phone'});
    process.emit({'event': 'incoming_batch', 'protocol': 'xiaomi', 'ip': peer.address, 'file_count': 1, 'total_bytes': 17});
    process.emit({'event': 'error', 'code': 'receive_failed', 'reason': 'user_rejected'});
    await process.finish();
    await done;
    expect(events, ['device', 'incoming_batch', 'error']);
    expect(jsonDecode(utf8.decode(process.written).trim().split('\n').last), {'command': 'reject'});
    await receiver.stop();
  });

  test('小米收发使用同一个匿名实例和发现得到的端口，来件只确认一次', () async {
    final folder = await Directory.systemTemp.createTemp('xiaomi-share-test-');
    addTearDown(() => folder.delete(recursive: true));
    final incoming = _Process();
    final receiver =
        await ShareBatchClient(
          probe: () async => XiaomiShareSupport.bidirectional,
          launch: () async => incoming,
        ).receive(
          local: local,
          broadcast: broadcast,
          output: Directory('${folder.path}/received'),
        );
    final receiveRequest = jsonDecode(utf8.decode(incoming.written)) as Map;
    expect(
      receiveRequest['local_instance_id'],
      matches(RegExp(r'^[0-9A-F]{8}$')),
    );
    final offered = Completer<void>();
    final events = receiver.events.listen((event) {
      if (event['event'] == 'incoming_batch') offered.complete();
    });
    incoming.emit({
      'event': 'incoming_batch',
      'protocol': 'xiaomi',
      'ip': peer.address,
      'file_count': 1,
      'total_bytes': 17,
    });
    await offered.future;
    expect(utf8.decode(incoming.written).trim().split('\n'), hasLength(1));
    receiver.decide(false);
    receiver.decide(true);
    incoming.emit({
      'event': 'error',
      'code': 'receive_failed',
      'reason': 'user_rejected',
    });
    await incoming.finish();
    await receiver.stop();
    await events.cancel();
    final lines = utf8.decode(incoming.written).trim().split('\n');
    expect(lines, hasLength(2));
    expect(jsonDecode(lines.last), {'command': 'reject'});

    final outgoing = _Process();
    final transfer =
        await ShareBatchClient(
          probe: () async => XiaomiShareSupport.bidirectional,
          launch: () async => outgoing,
        ).send(
          request: batch,
          local: local,
          peer: peer,
          port: 60123,
          protocol: ShareTransferProtocol.xiaomi,
        );
    final sendRequest = jsonDecode(utf8.decode(outgoing.written)) as Map;
    expect(sendRequest['protocol'], 'xiaomi');
    expect(sendRequest['port'], 60123);
    expect(
      sendRequest['local_instance_id'],
      receiveRequest['local_instance_id'],
    );
    outgoing.emit({
      'event': 'batch_sent',
      'file_count': 1,
      'total_bytes': 17,
      'remote_hash_verified': false,
    });
    await outgoing.finish();
    await transfer.result;
  });
}
