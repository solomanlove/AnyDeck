import '../adb/wireless/adb_wireless_state.dart';

/// Android 投屏的实际 ADB 通道类型；显示顺序与选路优先级独立。
enum MirrorTransportType {
  usb('mirrorTransportUsb'),
  tcp('mirrorTransportTcp'),
  wifi('mirrorTransportWifi');

  const MirrorTransportType(this.labelKey);
  final String labelKey;

  /// 首选 USB，有多个无线通道时先用已授权的 TLS。
  int get priority => switch (this) {
    usb => 0,
    wifi => 1,
    tcp => 2,
  };

  static MirrorTransportType fromDeviceId(String deviceId) {
    if (isPhysicalUsbId(deviceId)) return usb;
    return isWirelessTlsId(deviceId) ? wifi : tcp;
  }
}
