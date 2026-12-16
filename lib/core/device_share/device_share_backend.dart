/// 分享端固定的设备通道，监听前验证源设备可用性。
abstract interface class DeviceShareBackend {
  String get name;
  String get transportId;
  Future<void> prepare();
}
