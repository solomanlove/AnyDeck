// 固定网络快照不访问系统 WLAN 和用户的实际网络。
import 'package:any_deck/core/network/host_network_info.dart';
import 'package:any_deck/core/network/windows_network_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  WindowsNetworkSnapshot parse({
    bool allowed = true,
    String verified = '工作室 5G',
    int prefix = 23,
    String ip = '192.0.2.8',
  }) => WindowsNetworkSnapshot.parse({
    'locationAuthorized': allowed,
    'physicalInterfaces': ['以太网', '无线网络'],
    'addresses': [
      {'name': 'VPN', 'ipv4': '10.0.0.2', 'prefix': 24},
      {'name': '以太网', 'ipv4': '198.51.100.7', 'prefix': 28},
      {'name': '无线网络', 'ipv4': ip, 'prefix': prefix},
    ],
    'wifiInterfaces': [
      {
        'name': '无线网络',
        'connected': true,
        'ssid': '工作室 5G',
        'verifiedSsid': verified,
      },
    ],
  });

  test('Wi-Fi 优先并绑定实际前缀，物理地址中排除 VPN', () {
    final result = parse();
    expect(result.network.verifiedWifiSsid, '工作室 5G');
    expect(result.network.address?.ipv4, '192.0.2.8');
    expect(result.network.ipv4Addresses, hasLength(2));
    expect(result.prefix, 23);
  });

  test('拒绝授权、地址失效或身份冲突都不能触发自动共享', () {
    expect(
      parse(allowed: false).network.wifiStatus,
      HostWifiStatus.permissionRequired,
    );
    for (final result in [
      parse(allowed: false),
      parse(verified: '其他网络'),
      parse(prefix: 32),
      parse(ip: '169.254.1.1'),
      parse(ip: '::1'),
    ]) {
      expect(result.network.verifiedWifiSsid, isNull);
    }
  });
}
