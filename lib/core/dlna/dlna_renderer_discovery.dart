part of 'dlna_renderer_service.dart';

/// SSDP 发现只公布系统路由选中的网卡地址。
extension DlnaRendererDiscovery on DlnaRendererService {
  List<String> get _searchTargets => DlnaProtocol.searchTargetsFor(_uuid);

  Future<InternetAddress?> _addressFor(InternetAddress destination) {
    final now = DateTime.now();
    _discoveryAddressCache.removeWhere(
      (_, entry) => entry.expires.isBefore(now),
    );
    final key = destination.address;
    final cached = _discoveryAddressCache[key];
    if (cached != null) return cached.address;
    if (_discoveryAddressCache.length >= 32) {
      _discoveryAddressCache.remove(_discoveryAddressCache.keys.first);
    }
    final address = _resolveAddress(destination);
    _discoveryAddressCache[key] = (
      address: address,
      expires: now.add(const Duration(seconds: 30)),
    );
    return address;
  }

  Future<InternetAddress?> _resolveAddress(InternetAddress destination) async {
    if (Platform.isWindows) {
      return _resolveWindowsAddress(destination);
    }
    try {
      final route = await Process.run('/sbin/route', [
        '-n',
        'get',
        destination.address,
      ]).timeout(const Duration(seconds: 2));
      if (route.exitCode != 0) return null;
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      final address = DlnaDiscoveryAddress.select(
        route.stdout as String,
        destination,
        {
          for (final interface in interfaces)
            interface.name: interface.addresses,
        },
      );
      debugPrint(
        '[DLNA] route to=${destination.address} location=${address?.address ?? 'none'}',
      );
      return address;
    } catch (error) {
      debugPrint('[DLNA] route lookup failed: $error');
      return null;
    }
  }

  /// Windows 优先通过原生 IP Helper 路由表选址，其次按物理网卡快照匹配，最后兜底本地网卡列表。
  Future<InternetAddress?> _resolveWindowsAddress(
    InternetAddress destination,
  ) async {
    const channel = MethodChannel('any_deck/host_network');
    try {
      final routed = await channel
          .invokeMethod<String>('routeAddress', destination.address)
          .timeout(const Duration(seconds: 2));
      final parsed = routed == null ? null : InternetAddress.tryParse(routed);
      if (parsed != null &&
          parsed.type == InternetAddressType.IPv4 &&
          !parsed.isLoopback &&
          !parsed.isLinkLocal &&
          !parsed.isMulticast) {
        debugPrint(
          '[DLNA] route to=${destination.address} location=${parsed.address}',
        );
        return parsed;
      }
    } catch (error) {
      debugPrint('[DLNA] windows route lookup failed: $error');
    }

    try {
      final snapshot = await channel
          .invokeMapMethod<Object?, Object?>('read')
          .timeout(const Duration(seconds: 2));
      if (snapshot != null && snapshot.isNotEmpty) {
        final address = DlnaDiscoveryAddress.selectFromWindowsSnapshot(
          snapshot,
          destination,
        );
        if (address != null) {
          debugPrint(
            '[DLNA] snapshot route to=${destination.address} location=${address.address}',
          );
          return address;
        }
      }
    } catch (error) {
      debugPrint('[DLNA] windows snapshot lookup failed: $error');
    }

    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      final address = DlnaDiscoveryAddress.selectFallback(destination, {
        for (final interface in interfaces) interface.name: interface.addresses,
      });
      debugPrint(
        '[DLNA] fallback route to=${destination.address} location=${address?.address ?? 'none'}',
      );
      return address;
    } catch (error) {
      debugPrint('[DLNA] fallback route lookup failed: $error');
      return null;
    }
  }

  void _handleSearch(Datagram packet) {
    final text = ascii.decode(packet.data, allowInvalid: true);
    if (!text.toUpperCase().startsWith('M-SEARCH * HTTP/1.1')) {
      _nameMonitor?.observe(ReceiverSsdpReply(
        message: text, sender: packet.address,
      ));
      return;
    }
    final st = RegExp(
      r'^ST:\s*(.+)$',
      multiLine: true,
      caseSensitive: false,
    ).firstMatch(text)?.group(1)?.trim();
    if (st == null || !['ssdp:all', ..._searchTargets].contains(st)) {
      return;
    }
    debugPrint('[DLNA] discovery from=${packet.address.address} st=$st');
    unawaited(_replySearch(packet.address, packet.port, st));
  }

  Future<void> _replySearch(
    InternetAddress destination,
    int port,
    String st,
  ) async {
    final socket = _ssdp;
    final server = _http;
    if (socket == null || server == null) return;
    final address = await _addressFor(destination);
    if (address == null) return;
    for (final target in st == 'ssdp:all' ? _searchTargets : [st]) {
      final usn = DlnaProtocol.usnFor(target, deviceUuid: _uuid);
      final message =
          'HTTP/1.1 200 OK\r\nCACHE-CONTROL: max-age=300\r\nEXT:\r\nLOCATION: http://${address.address}:${server.port}/device.xml\r\nSERVER: $_serverHeader\r\nST: $target\r\nUSN: $usn\r\n\r\n';
      socket.send(ascii.encode(message), destination, port);
    }
  }

  Future<void> _advertise({required bool alive}) async {
    final socket = _ssdp;
    final server = _http;
    if (socket == null || server == null) return;
    final address = await _addressFor(DlnaRendererService._multicast);
    if (address == null) return;
    for (final target in _searchTargets) {
      final usn = DlnaProtocol.usnFor(target, deviceUuid: _uuid);
      final message =
          'NOTIFY * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nCACHE-CONTROL: max-age=300\r\nLOCATION: http://${address.address}:${server.port}/device.xml\r\nNT: $target\r\nNTS: ssdp:${alive ? 'alive' : 'byebye'}\r\nSERVER: $_serverHeader\r\nUSN: $usn\r\n\r\n';
      socket.send(ascii.encode(message), DlnaRendererService._multicast, 1900);
    }
  }
}
