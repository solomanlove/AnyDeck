import 'dart:io';

import 'package:any_deck/core/dlna/dlna_discovery_address.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('SSDP LOCATION 使用到手机路由的网卡地址，不使用 VPN 地址', () {
    final address = DlnaDiscoveryAddress.select(
      '   route to: 192.168.31.128\ninterface: en0\n',
      InternetAddress('192.168.31.128'),
      {
        'utun5': [InternetAddress('10.190.1.229')],
        'en0': [InternetAddress('192.168.31.12')],
      },
    );
    expect(address?.address, '192.168.31.12');
  });

  test('没有可用路由网卡时不公布其他网卡地址', () {
    final address = DlnaDiscoveryAddress.select(
      'interface: en7\n',
      InternetAddress('192.168.31.128'),
      {
        'utun5': [InternetAddress('10.190.1.229')],
      },
    );
    expect(address, isNull);
  });

  test('Windows 快照按物理网卡子网前缀匹配局域网手机，忽略 VPN 网卡', () {
    final snapshot = {
      'physicalInterfaces': ['以太网', 'WLAN'],
      'wifiInterfaces': [
        {'name': 'WLAN', 'connected': true},
      ],
      'addresses': [
        {'name': 'Clash', 'ipv4': '198.18.0.1', 'prefix': 16},
        {'name': '以太网', 'ipv4': '192.168.1.42', 'prefix': 24},
        {'name': 'WLAN', 'ipv4': '10.0.4.12', 'prefix': 22},
      ],
    };

    expect(
      DlnaDiscoveryAddress.selectFromWindowsSnapshot(
        snapshot,
        InternetAddress('192.168.1.88'),
      )?.address,
      '192.168.1.42',
    );
    // 非 /24 网段（/22）同样按前缀精确匹配
    expect(
      DlnaDiscoveryAddress.selectFromWindowsSnapshot(
        snapshot,
        InternetAddress('10.0.5.99'),
      )?.address,
      '10.0.4.12',
    );
  });

  test('Windows 快照组播广播优先选择已连接物理 Wi-Fi 或有线网卡，不公布 VPN 地址', () {
    final snapshot = {
      'physicalInterfaces': ['以太网', 'WLAN'],
      'wifiInterfaces': [
        {'name': 'WLAN', 'connected': true},
      ],
      'addresses': [
        {'name': 'Clash', 'ipv4': '198.18.0.1', 'prefix': 16},
        {'name': '以太网', 'ipv4': '192.168.1.42', 'prefix': 24},
        {'name': 'WLAN', 'ipv4': '192.168.31.12', 'prefix': 24},
      ],
    };

    expect(
      DlnaDiscoveryAddress.selectFromWindowsSnapshot(
        snapshot,
        InternetAddress('239.255.255.250'),
      )?.address,
      '192.168.31.12',
    );
  });

  test('Windows 兜底选址仅匹配同网段或常见物理网卡名，不误选虚拟网卡', () {
    final interfaces = {
      'vEthernet (WSL)': [InternetAddress('172.24.0.1')],
      'Clash': [InternetAddress('198.18.0.1')],
      '以太网': [InternetAddress('192.168.1.42')],
    };

    expect(
      DlnaDiscoveryAddress.selectFallback(
        InternetAddress('192.168.1.88'),
        interfaces,
      )?.address,
      '192.168.1.42',
    );
    expect(
      DlnaDiscoveryAddress.selectFallback(
        InternetAddress('239.255.255.250'),
        interfaces,
      )?.address,
      '192.168.1.42',
    );
    expect(
      DlnaDiscoveryAddress.selectFallback(
        InternetAddress('10.20.30.40'),
        {
          'Clash': [InternetAddress('198.18.0.1')],
        },
      ),
      isNull,
    );
  });
}
