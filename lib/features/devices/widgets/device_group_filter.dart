import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/device_groups/device_groups_controller.dart';
import '../../../core/providers/modules/registered_device_model.dart';
import 'device_group_selector.dart';
import 'device_groups_dialog.dart';

/// 设备工具栏中的分组入口，默认平台、自定义分组与管理菜单共用一处。
///
/// [selectedGroupId] 为空表示全部；[onChanged] 仅更新筛选，
/// [devices] 与 [names] 为未筛选的设备及展示名称，供管理弹窗勾选成员。
class DeviceGroupFilter extends ConsumerWidget {
  const DeviceGroupFilter({
    super.key,
    required this.selectedGroupId,
    required this.onChanged,
    required this.devices,
    required this.names,
  });

  final String? selectedGroupId;
  final ValueChanged<String?> onChanged;
  final List<RegisteredDevice> devices;
  final Map<String, String> names;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(deviceGroupsProvider);
    return DeviceGroupSelector(
      groups: (data.value ?? DeviceGroupsState()).groups,
      selectedGroupId: selectedGroupId,
      enabled: !data.isLoading,
      loadFailed: data.hasError,
      onSelected: (value) {
        if (value == '__retry') {
          ref.invalidate(deviceGroupsProvider);
        } else if (value == '__manage') {
          showDialog<void>(
            context: context,
            builder: (_) => DeviceGroupsDialog(
              devices: devices,
              names: names,
              initialGroupId: selectedGroupId,
            ),
          );
        } else {
          onChanged(value.isEmpty ? null : value);
        }
      },
    );
  }
}
