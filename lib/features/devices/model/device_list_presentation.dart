import '../../../app/l10n/app_localizations.dart';
import '../../../core/adb/discovered_device.dart';
import '../../../core/emulator/emulator_connection.dart';
import '../../../core/ios/ios_device_identity.dart';
import '../../../core/ios/ios_overview_details.dart';
import '../../../core/providers/modules/registered_device_model.dart';
import '../../../core/scrcpy/mirror_transport_type.dart';

/// 当前设备可用的连接通道；文案键供列表、设备墙和读屏说明共用。
enum DeviceConnectionKind {
  usb('deviceWorkspaceUsbConnected', 'deviceWorkspaceUsb'),
  tcp('connectionTcp', 'deviceWorkspaceTcp'),
  wireless('connectionWirelessDebug', 'deviceWorkspaceWifi'),
  iosNetwork('connectionIosNetwork', 'deviceWorkspaceWifi'),
  airplay('deviceWorkspaceAirplay', 'deviceWorkspaceAirplayConnection');

  const DeviceConnectionKind(this.fullLabelKey, this.shortLabelKey);

  /// Tooltip 和读屏使用的完整连接说明。
  final String fullLabelKey;

  /// 紧凑连接列使用的短名称。
  final String shortLabelKey;
}

/// 设备列表的名称、搜索与状态表达，复用本地概览数据，不启动设备探测。
class DeviceListPresentation {
  static const _emulatorTagKey = 'deviceEmulatorTag';
  static final _emulatorLabels = {
    for (final locale in AppLocalizations.supportedLocales)
      AppLocalizations(locale).t(_emulatorTagKey).toLowerCase(),
  };

  /// 自动标签与自定义标签共用同一字段，已有中英文模拟器标签时只显示一次。
  static String? automaticTag(RegisteredDevice device, AppLocalizations l10n) {
    if (!device.isEmulator) return null;
    final hasEmulatorTag = device.tags.any(
      (tag) => _emulatorLabels.contains(tag.trim().toLowerCase()),
    );
    return hasEmulatorTag ? null : l10n.t(_emulatorTagKey);
  }

  /// 设备列表、设备墙和编辑框使用相同的标签内容。
  static List<String> tags(RegisteredDevice device, AppLocalizations l10n) {
    final tag = automaticTag(device, l10n);
    return tag == null ? device.tags : [tag, ...device.tags];
  }

  /// ADB 发现、系统属性与旧编辑框分别可能使用下划线、连字符和空格。
  static bool matchesModel(RegisteredDevice device, String value) {
    final model = device.model?.trim();
    if (model == null || model.isEmpty) return false;
    if (device.isIos) {
      return value == model || IosModelSpec.byProductType[value]?.name == model;
    }
    String normalize(String text) =>
        text.replaceAll('_', ' ').replaceAll('-', ' ');
    return normalize(value) == normalize(model);
  }

  /// 旧编辑框曾把默认型号或 ID 随标签一起存成别名，读取时忽略这些占位值。
  static String? alias(RegisteredDevice device) {
    final custom = device.customName?.trim() ?? '';
    if (custom.isEmpty || custom == device.id || custom == device.serial) {
      return null;
    }
    return matchesModel(device, custom) ? null : custom;
  }

  static String name(RegisteredDevice device, String? overviewName) =>
      alias(device) ?? defaultName(device, overviewName);

  /// iOS 概览的 DeviceName 是手机昵称，列表按 ProductType 展示商品名。
  static String defaultName(RegisteredDevice device, String? overviewName) {
    if (device.isIos) {
      return IosDeviceIdentity.modelName(device.model) ?? device.id;
    }
    final marketing = overviewName?.trim() ?? '';
    if (marketing.isNotEmpty &&
        marketing != '-' &&
        marketing.toLowerCase() != 'unknown' &&
        marketing.toLowerCase() != 'null' &&
        marketing != device.id &&
        marketing != device.serial) {
      return marketing;
    }
    return device.defaultDisplayName;
  }

  static bool matches(
    RegisteredDevice device,
    String name,
    String query,
    bool onlineOnly, {
    required AppLocalizations l10n,
  }) {
    if (onlineOnly && !device.isOnline) return false;
    final needle = query.trim().toLowerCase();
    return needle.isEmpty ||
        [
          name,
          device.id,
          device.model,
          device.serial,
          device.wifiIp,
          device.remark,
          ...tags(device, l10n),
          ...device.connections,
        ].whereType<String>().any(
          (value) => value.toLowerCase().contains(needle),
        );
  }

  static String statusKey(RegisteredDevice device) {
    if (device.isOnline) return 'deviceOnline';
    return switch (device.status) {
      'unauthorized' => 'deviceUnauthorizedLabel',
      'offline' => 'deviceOffline',
      _ => 'deviceUnavailableLabel',
    };
  }

  /// 来源选择器按单条 Android 路由显示短标签，避免同一手机的多个通道混在一起。
  static String androidSourceLabelKey(DiscoveredDevice device) {
    if (device.isShared) return DeviceConnectionKind.tcp.shortLabelKey;
    if (EmulatorConnectionService.isTransport(device.id)) {
      return _emulatorTagKey;
    }
    return switch (MirrorTransportType.fromDeviceId(device.id)) {
      MirrorTransportType.usb => DeviceConnectionKind.usb.shortLabelKey,
      MirrorTransportType.tcp => DeviceConnectionKind.tcp.shortLabelKey,
      MirrorTransportType.wifi => DeviceConnectionKind.wireless.shortLabelKey,
    };
  }

  /// 返回全部真实在线通道，不把离线历史地址当成当前连接。
  ///
  /// iOS 依据发现的物理通道，Harmony 的 HDC 网络连接统一归为 TCP；
  /// 共享设备仅表示 TCP Bridge，AirPlay 会话则独立于设备调试在线状态。
  static List<DeviceConnectionKind> connections(
    RegisteredDevice device, {
    bool isAirplayMirroring = false,
  }) {
    final result = <DeviceConnectionKind>[];
    if (device.isOnline) {
      if (device.isShared) {
        result.add(DeviceConnectionKind.tcp);
      } else if (device.isIos) {
        if (device.hasUsbConnection) result.add(DeviceConnectionKind.usb);
        if (device.hasIosNetworkConnection) {
          result.add(DeviceConnectionKind.iosNetwork);
        }
      } else {
        if (device.hasUsbConnection) result.add(DeviceConnectionKind.usb);
        if (device.hasTcpConnection) result.add(DeviceConnectionKind.tcp);
        if (!device.isHarmony && device.hasWifiDebuggingConnection) {
          result.add(DeviceConnectionKind.wireless);
        }
      }
    }
    if (isAirplayMirroring) result.add(DeviceConnectionKind.airplay);
    return result;
  }
}
