import 'dart:io';

import '../network/windows_network_snapshot.dart';

/// 按系统路由选择 SSDP LOCATION 的本机地址，避免向局域网手机广播 VPN 地址。
class DlnaDiscoveryAddress {
  static final _physicalNamePattern = RegExp(
    r'^(en\d|eth\d|eno\d|ens\d|enp\d|wlan|wlp\d|wlx|wi-fi|ethernet|以太网|本地连接)',
    caseSensitive: false,
  );

  /// 解析 macOS `route -n get` 输出并匹配对应网卡 IPv4。
  static InternetAddress? select(
    String routeOutput,
    InternetAddress destination,
    Map<String, List<InternetAddress>> interfaces,
  ) {
    final name = RegExp(
      r'^\s*interface:\s*(\S+)',
      multiLine: true,
    ).firstMatch(routeOutput)?.group(1);
    final addresses = interfaces[name]
        ?.where(_isUsableIpv4)
        .toList();
    if (addresses == null || addresses.isEmpty) return null;

    final localAddress = RegExp(
      r'^\s*local addr:\s*(\S+)',
      multiLine: true,
    ).firstMatch(routeOutput)?.group(1);
    for (final address in addresses) {
      if (address.address == localAddress) return address;
    }
    for (final address in addresses) {
      if (_sameSlash24(address, destination)) {
        return address;
      }
    }
    return addresses.first;
  }

  /// 基于 Windows 原生网络快照选择物理网卡 IPv4：单播优先按前缀最长匹配，组播或跨网段使用当前活跃物理网卡。
  static InternetAddress? selectFromWindowsSnapshot(
    Map<Object?, Object?> snapshot,
    InternetAddress destination,
  ) {
    final physical = (snapshot['physicalInterfaces'] as List? ?? [])
        .whereType<String>()
        .toSet();
    final candidates = <({InternetAddress address, int? prefix})>[];
    for (final entry
        in (snapshot['addresses'] as List? ?? []).whereType<Map>()) {
      final name = entry['name'];
      final ip = entry['ipv4'];
      if (name is! String || !physical.contains(name) || ip is! String) {
        continue;
      }
      final parsed = InternetAddress.tryParse(ip);
      if (parsed == null || !_isUsableIpv4(parsed)) continue;
      final prefix = entry['prefix'];
      candidates.add((
        address: parsed,
        prefix: prefix is int && prefix > 0 && prefix <= 32 ? prefix : null,
      ));
    }
    if (candidates.isEmpty) return null;

    if (!destination.isMulticast && destination.rawAddress.length == 4) {
      InternetAddress? best;
      var bestPrefix = -1;
      for (final candidate in candidates) {
        final prefix = candidate.prefix ?? 24;
        if (_sameSubnet(candidate.address, destination, prefix) &&
            prefix > bestPrefix) {
          bestPrefix = prefix;
          best = candidate.address;
        }
      }
      if (best != null) return best;
    }

    final preferred = WindowsNetworkSnapshot.parse(snapshot).network.address;
    if (preferred != null) {
      final parsed = InternetAddress.tryParse(preferred.ipv4);
      if (parsed != null && _isUsableIpv4(parsed)) return parsed;
    }
    return candidates.first.address;
  }

  /// Windows 原生网络通道不可用时的兜底选址：单播仅匹配同 /24 网段，组播仅选择常见物理网卡名。
  static InternetAddress? selectFallback(
    InternetAddress destination,
    Map<String, List<InternetAddress>> interfaces,
  ) {
    if (!destination.isMulticast && destination.rawAddress.length == 4) {
      InternetAddress? fallback;
      for (final entry in interfaces.entries) {
        for (final address in entry.value) {
          if (!_isUsableIpv4(address) || !_sameSlash24(address, destination)) {
            continue;
          }
          if (_physicalNamePattern.hasMatch(entry.key)) return address;
          fallback ??= address;
        }
      }
      return fallback;
    }
    for (final entry in interfaces.entries) {
      if (!_physicalNamePattern.hasMatch(entry.key)) continue;
      for (final address in entry.value) {
        if (_isUsableIpv4(address)) return address;
      }
    }
    return null;
  }

  static bool _isUsableIpv4(InternetAddress address) {
    if (address.type != InternetAddressType.IPv4) return false;
    final raw = address.rawAddress;
    if (raw.length != 4) return false;
    return !address.isLoopback &&
        !address.isLinkLocal &&
        !address.isMulticast &&
        raw[0] != 0 &&
        raw[0] < 224;
  }

  static bool _sameSlash24(InternetAddress local, InternetAddress remote) =>
      _sameSubnet(local, remote, 24);

  static bool _sameSubnet(
    InternetAddress local,
    InternetAddress remote,
    int prefix,
  ) {
    final a = local.rawAddress;
    final b = remote.rawAddress;
    if (a.length != 4 || b.length != 4 || prefix <= 0 || prefix > 32) {
      return false;
    }
    final mask = prefix == 32 ? 0xFFFFFFFF : (0xFFFFFFFF << (32 - prefix));
    final aInt = (a[0] << 24) | (a[1] << 16) | (a[2] << 8) | a[3];
    final bInt = (b[0] << 24) | (b[1] << 16) | (b[2] << 8) | b[3];
    return (aInt & mask) == (bInt & mask);
  }
}
