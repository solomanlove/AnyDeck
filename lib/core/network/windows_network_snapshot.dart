import 'dart:io';

import 'package:flutter/services.dart';

import 'host_network_info.dart';

/// Windows 在一次原生查询中关联物理网卡、地址、前缀和当前 WLAN。
/// 不通过 SSID 显示文本、连接配置名称或扫描缓存推断是否可信。
class WindowsNetworkSnapshot {
  WindowsNetworkSnapshot._(this.network, this.prefix);

  final HostNetworkInfo network;
  final int? prefix;

  static Future<WindowsNetworkSnapshot> read({required bool forSharing}) async {
    const channel = MethodChannel('any_deck/host_network');
    final data = await channel
        .invokeMapMethod<Object?, Object?>(
          forSharing ? 'readForSharing' : 'read',
        )
        .timeout(const Duration(seconds: 5));
    return parse(data ?? const {});
  }

  static WindowsNetworkSnapshot parse(Map<Object?, Object?> data) {
    final physical = (data['physicalInterfaces'] as List? ?? [])
        .whereType<String>()
        .toSet();
    final addresses = <HostNetworkAddress>[];
    final prefixes = <HostNetworkAddress, int>{};
    for (final entry in (data['addresses'] as List? ?? []).whereType<Map>()) {
      final name = entry['name'];
      final ip = entry['ipv4'];
      final prefix = entry['prefix'];
      if (name is! String ||
          !physical.contains(name) ||
          ip is! String ||
          InternetAddress.tryParse(ip)?.type != InternetAddressType.IPv4) {
        continue;
      }
      final address = HostNetworkAddress(name, ip);
      addresses.add(address);
      if (prefix is int && prefix > 0 && prefix < 31) {
        prefixes[address] = prefix;
      }
    }
    final links = <Map<Object?, Object?>>[];
    for (final link
        in (data['wifiInterfaces'] as List? ?? []).whereType<Map>()) {
      if (!physical.contains(link['name']) || link['connected'] != true) {
        continue;
      }
      final ssid = link['ssid'];
      final trusted =
          data['locationAuthorized'] == true &&
          ssid is String &&
          ssid.isNotEmpty &&
          !ssid.contains('\u0000') &&
          ssid == link['verifiedSsid'] &&
          prefixes.keys.any(
            (address) =>
                address.interfaceName == link['name'] &&
                !InternetAddress(address.ipv4).isLinkLocal &&
                !InternetAddress(address.ipv4).isLoopback,
          );
      links.add({
        'name': link['name'],
        'connected': true,
        if (trusted) 'ssid': ssid,
        if (trusted) 'verifiedSsid': ssid,
      });
    }
    final info = HostNetworkInfo.resolve({
      ...data,
      'wifiInterfaces': links,
      'physicalInterfaces': physical.toList(),
    }, addresses);
    return WindowsNetworkSnapshot._(info, prefixes[info.address]);
  }
}
