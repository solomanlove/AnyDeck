import 'package:any_deck/core/airplay/airplay_server_service.dart';
import 'package:any_deck/core/airplay/airplay_server_state.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/features/overview/controller/online_device_count_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 使用内存快照验证在线数量，不启动设备发现或 AirPlay 服务。
class _Registry extends DeviceRegistryNotifier {
  @override
  List<RegisteredDevice> build() => const [];

  void update(List<RegisteredDevice> devices) => state = devices;
}

class _AirPlay extends AirPlayServerNotifier {
  @override
  AirPlaySessionData? build() => null;

  void update(AirPlaySessionData? session) => state = session;
}

void main() {
  test('在线数量排除离线设备并按设备列表规则合并 AirPlay', () {
    final container = ProviderContainer.test(
      overrides: [
        deviceRegistryProvider.overrideWith(_Registry.new),
        airplaySessionProvider.overrideWith(_AirPlay.new),
      ],
    );
    container.listen(onlineDeviceCountProvider, (_, _) {});
    int count() => container.read(onlineDeviceCountProvider);
    final registry = container.read(deviceRegistryProvider.notifier) as _Registry;
    final airplay = container.read(airplaySessionProvider.notifier) as _AirPlay;

    expect(count(), 0);
    registry.update(const [
      RegisteredDevice(id: 'android', status: 'device', isOnline: true),
      RegisteredDevice(id: 'offline', status: 'offline', isOnline: false),
      RegisteredDevice(
        id: 'ios',
        status: 'offline',
        model: 'iPhone X',
        isIos: true,
        isOnline: false,
      ),
    ]);
    expect(count(), 1);
    airplay.update(const AirPlaySessionData(
      id: 1,
      serverName: 'AnyDeck',
      rtspPort: 7000,
      videoPort: 7100,
      status: AirPlayServerStatus.mirroring,
      clientName: 'iPhone X',
      additionalSessions: [
        AirPlaySessionData(
          id: 2,
          serverName: 'AnyDeck',
          rtspPort: 7001,
          videoPort: 7101,
          status: AirPlayServerStatus.mirroring,
          clientModel: 'iPad',
        ),
      ],
    ));
    // 已有的 iPhone 行转为在线，另一台仅 AirPlay 设备新增一行。
    expect(count(), 3);
    airplay.update(null);
    expect(count(), 1);
    registry.update(const []);
    expect(count(), 0);
  });
}
