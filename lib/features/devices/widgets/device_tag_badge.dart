import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/app_theme.dart';
import 'device_item_tooltip.dart';

/// 设备墙和列表共用的分类与录屏标签，放入 Wrap 可自动换行。
///
/// 默认构造使用主题主色展示用户输入的 [tag]，过长时通过 Tooltip 保留全文。
/// [DeviceTagBadge.recording] 使用本地化状态与红色主题色。
class DeviceTagBadge extends StatelessWidget {
  const DeviceTagBadge({super.key, required this.tag}) : _recording = false;

  /// 设备录制时在名称旁展示本地化状态，使用当前主题的红色语义色。
  DeviceTagBadge.recording(BuildContext context, {super.key})
    : tag = context.l10n.t('deviceRecordingBadge'),
      _recording = true;

  final String tag;
  final bool _recording;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = _recording ? scheme.error : scheme.primary;
    final background = _recording
        ? scheme.errorContainer
        : scheme.primaryContainer;
    return DeviceItemTooltip(
      message: tag,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
        decoration: BoxDecoration(
          color: background.withValues(alpha: .5),
          borderRadius: AppThemeSizes.radiusSmall,
          border: Border.all(
            color: color.withValues(alpha: .2),
            width: AppThemeSizes.borderWidth,
          ),
        ),
        child: Text(
          tag,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 10,
            height: 1.4,
            color: color,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
