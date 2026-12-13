import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../core/adb/discovered_device.dart';
import 'platform_distribution_type.dart';

/// 设备工作区按系统共享偏好，不依赖序列号、连接方式或当前语言。
PlatformDistributionType deviceTabPlatform(DiscoveredDevice device) {
  if (device.isIos) return PlatformDistributionType.ios;
  if (device.isHarmony) return PlatformDistributionType.harmony;
  return PlatformDistributionType.android;
}

/// 手机管理标签页采用 Dashboard 的稳定编号，显示位置不参与路由。
@immutable
class DeviceTabLayout {
  DeviceTabLayout._(this.platform, Iterable<int> order, Iterable<int> hidden)
    : order = List.unmodifiable(order),
      hidden = Set.unmodifiable(hidden);

  factory DeviceTabLayout.defaults(PlatformDistributionType platform) =>
      DeviceTabLayout._(platform, defaultOrder(platform), const {});

  final PlatformDistributionType platform;
  final List<int> order;
  final Set<int> hidden;

  static const _shared = [0, 1, 2, 6, 3, 4];
  static const _harmony = [..._shared, 9, 7, 5, 10, 11];

  /// 固定列表也供设置索引使用，无需读取或创建用户偏好。
  static List<int> defaultOrder(PlatformDistributionType platform) =>
      switch (platform) {
        PlatformDistributionType.android => const [..._harmony, 15],
        PlatformDistributionType.harmony => _harmony,
        PlatformDistributionType.ios => const [..._shared, 7, 9],
      };

  List<int> get visible => order.where((id) => !hidden.contains(id)).toList();

  int get visibleCount => order.length - hidden.length;

  bool get isDefault =>
      hidden.isEmpty && listEquals(order, defaultOrder(platform));

  /// 离线能力独立于显隐偏好。通知、详情等明确指定目标的入口仍可打开工具。
  bool canOpen(int id, {required bool online}) =>
      order.contains(id) &&
      (online ||
          id == 0 ||
          platform == PlatformDistributionType.android &&
              const {1, 2, 15}.contains(id));

  /// 离线时可能所有已显示项均不可用，临时展示概览内容，不改写用户布局。
  int firstAvailable({required bool online}) => order.firstWhere(
    (id) => !hidden.contains(id) && canOpen(id, online: online),
    orElse: () => 0,
  );

  bool canHide(int id) =>
      order.contains(id) && !hidden.contains(id) && visibleCount > 1;

  DeviceTabLayout setVisible(int id, bool show) {
    if (show ? !hidden.contains(id) : !canHide(id)) return this;
    final next = {...hidden};
    if (show) {
      next.remove(id);
    } else {
      next.add(id);
    }
    return DeviceTabLayout._(platform, order, next);
  }

  DeviceTabLayout showAll() =>
      hidden.isEmpty ? this : DeviceTabLayout._(platform, order, const {});

  /// 侧栏只交换可见项的位置，隐藏项保留原位。编辑器则可拖动完整列表。
  /// Flutter 的 onReorderItem 已将目标位置换算为移除源项之后的索引。
  DeviceTabLayout reorder(int from, int to, {bool visibleOnly = false}) {
    final items = visibleOnly ? visible : order.toList();
    if (from == to ||
        from < 0 ||
        from >= items.length ||
        to < 0 ||
        to >= items.length) {
      return this;
    }
    items.insert(to, items.removeAt(from));
    var index = 0;
    return DeviceTabLayout._(
      platform,
      visibleOnly
          ? [for (final id in order) hidden.contains(id) ? id : items[index++]]
          : items,
      hidden,
    );
  }

  String encode() => jsonEncode({'order': order, 'hidden': hidden.toList()});

  /// 过滤未知、跨平台和重复编号，升级新增的标签按默认顺序补在末尾。
  factory DeviceTabLayout.decode(
    PlatformDistributionType platform,
    String? raw,
  ) {
    if (raw == null) return DeviceTabLayout.defaults(platform);
    final Object? data;
    try {
      data = jsonDecode(raw);
    } on FormatException {
      return DeviceTabLayout.defaults(platform);
    }
    if (data is! Map) return DeviceTabLayout.defaults(platform);
    final defaults = defaultOrder(platform);
    Iterable<int> valid(Object? value) => value is List
        ? value.whereType<int>().where(defaults.contains)
        : const [];
    final order = {...valid(data['order']), ...defaults};
    final hidden = valid(data['hidden']).toSet();
    if (hidden.length == order.length) hidden.remove(order.first);
    return DeviceTabLayout._(platform, order, hidden);
  }
}
