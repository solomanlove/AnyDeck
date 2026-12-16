part of 'device_registry_providers.dart';

/// 每次上线独立记录核验结果，避免旧地址的迟到响应覆盖重新连接的设备。
class _HarmonyIdentityCheck {
  String? serial;
}

/// 旧版概览可能把 USB 连接名当成序列号。双通道同时在线时补查真实身份。
extension _DeviceRegistryHarmonyIdentity on DeviceRegistryNotifier {
  void _verifyHarmonyChannels(Map<String, DiscoveredDevice> devices) {
    final ids = {
      for (final device in devices.values)
        if (device.isHarmony && device.isOnline && !device.isShared) device.id,
    };
    _harmonyChecks.removeWhere(
      (id, _) =>
          devices[id]?.isOnline != true || devices[id]?.isHarmony != true,
    );
    // 异步加载的历史快照不能覆盖本次上线已确认的身份。
    for (final entry in _harmonyChecks.entries) {
      final serial = entry.value.serial;
      if (serial != null) _serialMap[entry.key] = serial;
    }
    if (!ids.any(DeviceRegistryStorage.isNetworkId) ||
        ids.every(DeviceRegistryStorage.isNetworkId)) {
      return;
    }
    for (final id in ids) {
      // 缺少元数据时，完整探测本身已包含 SN / UDID 查询。
      if (_pendingFetchIds.contains(id) ||
          _attemptedFetchIds.contains(id) ||
          _harmonyChecks.containsKey(id)) {
        continue;
      }
      final check = _harmonyChecks[id] = _HarmonyIdentityCheck();
      unawaited(_checkHarmonyIdentity(id, check));
    }
  }

  Future<void> _checkHarmonyIdentity(
    String id,
    _HarmonyIdentityCheck check,
  ) async {
    final serial = await _registryRef
        .read(hdcServiceProvider)
        .getDeviceSerial(id);
    if (_isDisposed ||
        _harmonyChecks[id] != check ||
        serial == null ||
        serial == id ||
        !DiscoveredDevice.hasUsableId(serial) ||
        DeviceRegistryStorage.isNetworkId(serial)) {
      return;
    }
    check.serial = serial;
    if (_serialMap[id] == serial) return;
    _publishRegistrySnapshot(_lastActiveDevices);
    try {
      await DeviceOverviewCache().updateIdentity(id, serial: serial);
    } catch (_) {
      // 磁盘写入失败时仍保留已核验的在线身份。
    }
  }

  void _scheduleHarmonyMetadataProbe(String id) {
    final check = _harmonyChecks[id] = _HarmonyIdentityCheck();
    Future.microtask(() async {
      bool hasValidInfo = false;
      try {
        if (_isDisposed || _harmonyChecks[id] != check) return;
        final hdc = _registryRef.read(hdcServiceProvider);
        // 读取历史可能在 HDC 返回前替换整张映射，先收集本次探测的身份。
        final identities = <String, String>{};
        hasValidInfo = await DeviceMetadataProbeService.probeAndSyncHarmony(
          hdc: hdc,
          id: id,
          serialMap: identities,
          androidVersions: _androidVersions,
          sdkVersions: _sdkVersions,
          models: _models,
          products: _products,
          ipAddresses: _ipAddresses,
          storage: _storage,
        );
        if (_harmonyChecks[id] == check) {
          check.serial = identities[id];
        }
      } finally {
        _pendingFetchIds.remove(id);
        if (hasValidInfo && _harmonyChecks[id] == check) {
          _attemptedFetchIds.add(id);
        }
        if (!_isDisposed) {
          final activeDevices =
              _registryRef.read(discoveredDevicesProvider).value ??
              _lastActiveDevices;
          _publishRegistrySnapshot(activeDevices);
        }
      }
    });
  }
}
