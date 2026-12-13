import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/providers/modules/dashboard_state_providers.dart';
import '../model/device_tab_layout.dart';
import '../model/platform_distribution_type.dart';

/// 仅主窗口的手机工作区和设置页共用，无需投屏子窗口参与读写。
final deviceTabsProvider =
    NotifierProvider.family<
      DeviceTabsController,
      DeviceTabLayout,
      PlatformDistributionType
    >(DeviceTabsController.new);

/// 主窗口首次布局前一次性恢复三个平台，避免先显示默认列表或误入隐藏页。
Future<void> restoreDeviceTabs(ProviderContainer container) async {
  await Future.wait([
    for (final platform in PlatformDistributionType.values)
      container.read(deviceTabsProvider(platform).notifier).restore(),
  ]);
}

/// 各平台独立存取完整快照，先更新界面，再按操作顺序串行落盘。
class DeviceTabsController extends Notifier<DeviceTabLayout> {
  DeviceTabsController(this.platform);

  final PlatformDistributionType platform;
  Future<bool> _pending = Future.value(true);
  String get _key => 'dashboard.deviceTabs.v1.${platform.id}';

  @override
  DeviceTabLayout build() => DeviceTabLayout.defaults(platform);

  Future<void> restore() async {
    final before = state;
    try {
      final preferences = await SharedPreferences.getInstance();
      if (ref.mounted && identical(before, state)) {
        state = DeviceTabLayout.decode(platform, preferences.getString(_key));
      }
    } catch (error) {
      debugPrint('读取手机标签页布局失败：$error');
    }
  }

  Future<bool> reorder(int from, int to, {bool visibleOnly = false}) =>
      _save(state.reorder(from, to, visibleOnly: visibleOnly));

  Future<bool> setVisible(int id, bool show) =>
      _save(state.setVisible(id, show));

  Future<bool> showAll() => _save(state.showAll());

  Future<bool> reset() => _save(DeviceTabLayout.defaults(platform));

  Future<bool> _save(DeviceTabLayout next) {
    if (identical(next, state)) return _pending;
    state = next;
    return _pending = _pending.then((_) async {
      try {
        final preferences = await SharedPreferences.getInstance();
        // 恢复默认后让后续版本继续使用内置顺序。
        if (next.isDefault) return await preferences.remove(_key);
        return await preferences.setString(_key, next.encode());
      } catch (error) {
        debugPrint('保存手机标签页布局失败：$error');
        return false;
      }
    });
  }
}

/// 设置页可以独立切换编辑平台。设备系统变化时重新定位，普通设备刷新不覆盖手选项。
final deviceTabSettingsPlatformProvider =
    NotifierProvider.autoDispose<
      DeviceTabSettingsPlatformController,
      PlatformDistributionType
    >(DeviceTabSettingsPlatformController.new);

class DeviceTabSettingsPlatformController
    extends Notifier<PlatformDistributionType> {
  @override
  PlatformDistributionType build() =>
      ref.watch(
        selectedDeviceProvider.select(
          (device) => device == null ? null : deviceTabPlatform(device),
        ),
      ) ??
      PlatformDistributionType.android;

  void select(PlatformDistributionType platform) => state = platform;
}
