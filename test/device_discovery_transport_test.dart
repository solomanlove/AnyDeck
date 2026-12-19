import 'dart:async';

import 'package:any_deck/core/adb/adb_service.dart';
import 'package:any_deck/core/adb/device_discovery_tracker.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:any_deck/core/adb/adb_track_session.dart';

const _phone = DiscoveredDevice(
  id: 'fixture-phone',
  status: 'device',
  model: 'Fixture_Phone',
  product: 'fixture_product',
  transportId: '72',
);

/// 可控事件流，传输分帧另由 Socket 集成测试覆盖。
class _Session extends AdbTrackSession {
  final done = Completer<void>();
  late void Function(String) send;
  @override
  Future<void> listen(void Function(String) publish) {
    send = publish;
    return done.future;
  }

  @override
  void close() {
    if (!done.isCompleted) done.complete();
  }
}

class _TrackingAdb extends AdbService {
  final sessions = <_Session>[];
  _Session open() {
    expect(sessions.every((s) => s.done.isCompleted), isTrue);
    sessions.add(_Session());
    return sessions.last;
  }
  @override
  Future<List<DiscoveredDevice>> listDevices() async => [_phone];

  void publish(String transportId) {
    sessions.last.send(
      '${_phone.id}\tdevice product:${_phone.product} '
      'model:${_phone.model} transport_id:$transportId\n',
    );
  }
}

/// 模拟 Windows 在首次引导后完成 ADB 安装。
class _InstallingAdb extends _TrackingAdb {
  bool installed = false;

  @override
  Future<List<DiscoveredDevice>> listDevices() async {
    if (!installed) throw const AdbToolMissing();
    return super.listDevices();
  }
}

void main() {
  test('缺失 ADB 不启动监听，安装后按退避周期自动恢复', () {
    fakeAsync((clock) {
      final adb = _InstallingAdb();
      final tracker = DeviceDiscoveryTracker(
        adbService: adb,
        createSession: adb.open,
      );
      clock.flushMicrotasks();
      expect(adb.sessions, isEmpty);
      expect(tracker.lastError, isNull);
      adb.installed = true;
      clock.elapse(const Duration(seconds: 2));
      expect(adb.sessions, hasLength(1));
      expect(tracker.currentDevices.single, _phone);
      tracker.dispose();
      clock.flushMicrotasks();
    });
  });

  test('监听退避封顶，稳定后重置，恢复事件合并，释放后停止', () {
    fakeAsync((clock) {
      final adb = _TrackingAdb();
      final tracker = DeviceDiscoveryTracker(adbService: adb, createSession: adb.open);
      clock.flushMicrotasks();
      for (final seconds in [2, 4, 8, 16, 32, 60, 60]) {
        adb.publish('72');
        adb.sessions.last.close();
        clock.flushMicrotasks();
        expect(tracker.retrySeconds, seconds);
        final count = adb.sessions.length;
        clock.elapse(Duration(seconds: seconds - 1));
        expect(adb.sessions, hasLength(count));
        clock.elapse(const Duration(seconds: 1));
        expect(adb.sessions, hasLength(count + 1));
      }
      adb.publish('72');
      clock.elapse(const Duration(seconds: 31));
      adb.sessions.last.close();
      clock.flushMicrotasks();
      expect(tracker.retrySeconds, 2);
      clock.elapse(const Duration(seconds: 2));
      final count = adb.sessions.length;
      tracker.recover();
      tracker.recover();
      clock.flushMicrotasks();
      expect(adb.sessions, hasLength(count + 1));
      tracker.dispose();
      tracker.dispose();
      clock.elapse(const Duration(minutes: 3));
      expect(adb.sessions.last.done.isCompleted, isTrue);
      expect(adb.sessions, hasLength(count + 1));
    });
  });

  test('在线设备仅 transport 改变时发布新快照并更新共享可读取的绑定', () {
    fakeAsync((clock) {
      final adb = _TrackingAdb();
      final tracker = DeviceDiscoveryTracker(adbService: adb, createSession: adb.open);
      final updates = <List<DiscoveredDevice>>[];
      tracker.deviceStream.listen(updates.add);
      try {
        clock.flushMicrotasks();
        expect(updates, hasLength(1));
        expect(tracker.currentDevices.single.transportId, '72');

        adb.publish('99');
        clock.flushMicrotasks();

        expect(updates, hasLength(2));
        expect(updates.last.single.id, _phone.id);
        expect(updates.last.single.status, _phone.status);
        expect(updates.last.single.model, _phone.model);
        expect(updates.last.single.product, _phone.product);
        expect(updates.last.single.transportId, '99');
        expect(tracker.currentDevices, same(updates.last));
        expect(tracker.currentDevices.single.transportId, '99');
      } finally {
        tracker.dispose();
        clock.flushMicrotasks();
      }
    });
  });

  test('设备和 transport 均未改变时不重复发布 track-devices 快照', () {
    fakeAsync((clock) {
      final adb = _TrackingAdb();
      final tracker = DeviceDiscoveryTracker(adbService: adb, createSession: adb.open);
      final updates = <List<DiscoveredDevice>>[];
      tracker.deviceStream.listen(updates.add);
      try {
        clock.flushMicrotasks();
        final initial = tracker.currentDevices;

        adb.publish('72');
        adb.publish('72');
        clock.flushMicrotasks();

        expect(updates, hasLength(1));
        expect(tracker.currentDevices, same(initial));
      } finally {
        tracker.dispose();
        clock.flushMicrotasks();
      }
    });
  });
}
