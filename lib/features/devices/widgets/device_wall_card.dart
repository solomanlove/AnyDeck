import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/app_icon.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widget/app_asset_image.dart';
import '../../../core/device_info/brand_logo_helper.dart';
import 'device_tag_badge.dart';
import 'device_wall_phone.dart';

/// 设备墙中的手机卡片，只负责展示，设备命令与选择状态由宿主持有。
///
/// [name]、[systemVersion]、[statusLabel] 和 [ipAddress] 来自实际设备资料；
/// [ipAddress] 缺失或为空白时省略整行，操作区紧接系统版本。
/// [statusDescription] 为 Tooltip 和读屏保留完整连接说明，省略时使用短状态。
/// [brand]、[manufacturer] 用于匹配图标，[coverTitle]、[coverHint] 是没有可用截图时的封面信息，
/// [screenshot] 仅接受真实截图，不会生成模拟的手机内容。
/// [phoneWidth] 决定手机尺寸，默认 120px 并保持 9:18.5 的比例。
/// 品牌 Logo 复用项目资源，封面和名称旁均展示，真实截图不会遮蔽品牌身份。
/// [tags] 为用户维护的设备标识，非空标签在名称下居中换行，只负责展示。
/// [isRecording] 为 true 时，在设备名称下优先展示红色录屏标识。
/// [batchMode] 为 true 时显示勾选框并隐藏操作栏；[selected]、[selectable]
/// 和 [onSelected] 由父级管理，点击卡片任意非交互空白或手机均可选择。
/// 普通模式下主按钮通过 [onOpen] 投屏或重连，设备名称通过 [onInfo] 打开详情。
/// 在线设备设置 [previewOpensWorkspace] 后，点击手机预览也调用 [onInfo]，
/// 其他卡片的预览沿用 [onOpen]。
/// [onMore] 打开操作菜单，[onSecondaryTapDown] 复用设备右键菜单。
/// [busy] 阻止重复打开，[actionLabel] 和 [actionIcon] 表达当前主操作。
class DeviceWallCard extends StatelessWidget {
  const DeviceWallCard({
    super.key,
    required this.name,
    required this.systemVersion,
    required this.statusLabel,
    required this.brand,
    required this.coverTitle,
    required this.coverHint,
    required this.actionLabel,
    required this.online,
    this.manufacturer,
    this.statusDescription,
    this.tags = const [],
    this.isRecording = false,
    this.ipAddress,
    this.screenshot,
    this.batchMode = false,
    this.selected = false,
    this.selectable = true,
    this.busy = false,
    this.phoneWidth = 120,
    this.actionIcon = Icons.ondemand_video_outlined,
    this.previewOpensWorkspace = false,
    this.onOpen,
    this.onInfo,
    this.onMore,
    this.onSelected,
    this.onSecondaryTapDown,
  });

  /// 卡片与设备墙工具栏共用复选框尺寸及内边距，使全选和首列勾选框对齐。
  static const selectionSize = 21.0;

  /// 窄窗口双列布局适当缩减卡片内边距。
  static double insetFor(double windowWidth) => windowWidth <= 490 ? 6 : 8;

  final String name;
  final String systemVersion;
  final String statusLabel;
  final String? statusDescription;
  final String brand;
  final String? manufacturer;
  final String coverTitle;
  final String coverHint;
  final String actionLabel;
  final bool online;
  final List<String> tags;
  final bool isRecording;
  final String? ipAddress;
  final Uint8List? screenshot;
  final bool batchMode;
  final bool selected;
  final bool selectable;
  final bool busy;
  final double phoneWidth;
  final IconData actionIcon;
  final bool previewOpensWorkspace;
  final VoidCallback? onOpen;
  final VoidCallback? onInfo;
  final VoidCallback? onMore;
  final ValueChanged<bool>? onSelected;
  final GestureTapDownCallback? onSecondaryTapDown;

  VoidCallback? get _select =>
      selectable && onSelected != null ? () => onSelected!(!selected) : null;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inset = insetFor(MediaQuery.sizeOf(context).width);
    final checked = batchMode && selected;
    final surface = batchMode ? theme.appColors.panelSurface : Colors.transparent;
    final border = batchMode ? theme.appColors.subtleBorder : Colors.transparent;
    final onPreview = previewOpensWorkspace ? onInfo : onOpen;
    final previewActionLabel = batchMode
        ? context.l10n.t('selectDevice')
        : previewOpensWorkspace
        ? context.l10n.t('deviceWorkspaceOpen')
        : actionLabel;
    final logoAsset = brand.toLowerCase().contains('harmony')
        ? AppIcons.huawei
        : BrandLogoHelper.getBrandLogoAsset(brand, manufacturer: manufacturer) ??
              BrandLogoHelper.getBrandLogoAsset(name) ??
              AppIcons.androidDefaultAppIcon;
    return Semantics(
      container: true,
      label: '$name，${statusDescription ?? statusLabel}',
      selected: batchMode ? selected : null,
      child: Material(
        color: checked ? theme.deviceSelectionBackground : surface,
        shape: RoundedRectangleBorder(
          borderRadius: AppThemeSizes.radiusLarge,
          side: BorderSide(
            color: checked ? theme.deviceSelectionBorder : border,
            width: checked
                ? AppThemeSizes.strongBorderWidth
                : AppThemeSizes.borderWidth,
          ),
        ),
        child: InkWell(
          onTap: batchMode ? _select : null,
          onSecondaryTapDown: batchMode ? null : onSecondaryTapDown,
          hoverColor: batchMode
              ? theme.appColors.hoverSurface
              : theme.appColors.panelSurface,
          borderRadius: AppThemeSizes.radiusLarge,
          child: Padding(
            padding: EdgeInsets.all(inset),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildStatus(context),
                const SizedBox(height: 6),
                DeviceWallPhone(
                  width: phoneWidth,
                  logoAsset: logoAsset,
                  online: online,
                  screenshot: screenshot,
                  brand: brand,
                  title: coverTitle,
                  hint: coverHint,
                  semanticLabel: '$previewActionLabel $name',
                  onTap: batchMode
                      ? _select
                      : busy
                      ? null
                      : onPreview,
                ),
                const SizedBox(height: 8),
                _buildCaption(context, logoAsset),
                if (!batchMode) ...[
                  const SizedBox(height: 6),
                  _buildActions(context),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStatus(BuildContext context) {
    final theme = Theme.of(context);
    final foreground = online
        ? theme.appColors.success
        : theme.colorScheme.onSurfaceVariant;
    // 批量模式使用整张卡片的宽度，双通道状态不会把预览挤到下一行。
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: batchMode ? double.infinity : phoneWidth,
        minHeight: selectionSize,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (batchMode) ...[
            SizedBox.square(
              dimension: selectionSize,
              child: Checkbox(
                activeColor: theme.colorScheme.onSurface,
                checkColor: theme.colorScheme.surface,
                side: theme.deviceSelectionCheckboxSide,
                overlayColor: WidgetStatePropertyAll(
                  theme.appColors.hoverSurface,
                ),
                value: selected,
                onChanged: selectable && onSelected != null
                    ? (value) => onSelected!(value ?? false)
                    : null,
                semanticLabel: '${context.l10n.t('selectDevice')} $name',
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
              ),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: _buildConnectionBadge(theme),
              ),
            ),
          ] else ...[
            if (online && MediaQuery.sizeOf(context).width > 490) ...[
              Icon(Icons.circle, size: 5, color: foreground),
              const SizedBox(width: 4),
            ],
            Flexible(child: _statusText(foreground)),
          ],
        ],
      ),
    );
  }

  // 用圆点表达在线状态，文字使用中性色，避免主题色在浅底上难以辨认。
  Widget _buildConnectionBadge(ThemeData theme) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: theme.appColors.subtleSurface,
      borderRadius: AppThemeSizes.radiusNavigation,
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (online) ...[
          Icon(Icons.circle, size: 6, color: theme.appColors.success),
          const SizedBox(width: 4),
        ],
        Flexible(child: _statusText(theme.colorScheme.onSurfaceVariant)),
      ],
    ),
  );

  // 保留完整连接说明，窄卡片上的省略文字可通过悬停查看。
  Widget _statusText(Color color) => Tooltip(
    message: statusDescription ?? statusLabel,
    excludeFromSemantics: true,
    child: Text(
      statusLabel,
      textAlign: TextAlign.right,
      maxLines: batchMode ? 1 : null,
      overflow: batchMode ? TextOverflow.ellipsis : null,
      style: TextStyle(fontSize: 11, color: color),
    ),
  );

  Widget _buildCaption(BuildContext context, String logoAsset) {
    final theme = Theme.of(context);
    final visibleTags = tags.where((tag) => tag.trim().isNotEmpty).toList();
    final address = ipAddress;
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final metaStyle = TextStyle(
      fontSize: 11,
      height: 15 / 11,
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: 18 * textScale),
          child: InkWell(
            onTap: batchMode ? _select : onInfo,
            borderRadius: AppThemeSizes.radiusSmall,
            child: SizedBox(
              width: double.infinity,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ClipRRect(
                    borderRadius: AppThemeSizes.radiusSmall,
                    child: AppAssetImage(logoAsset, width: 18, height: 18),
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      name,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: MediaQuery.sizeOf(context).width <= 490
                            ? 12
                            : 13,
                        height: 18 / 13,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (isRecording || visibleTags.isNotEmpty) ...[
          const SizedBox(height: 3),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 4,
            runSpacing: 3,
            children: [
              if (isRecording) DeviceTagBadge.recording(context),
              for (final tag in visibleTags) DeviceTagBadge(tag: tag),
            ],
          ),
        ],
        const SizedBox(height: 2),
        Text(systemVersion, textAlign: TextAlign.center, style: metaStyle),
        if (address != null && address.trim().isNotEmpty)
          Text(address, textAlign: TextAlign.center, style: metaStyle),
      ],
    );
  }

  Widget _buildActions(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Flexible(
          child: SizedBox(
            width: 104,
            child: OutlinedButton(
              onPressed: busy ? null : onOpen,
              style: OutlinedButton.styleFrom(
                // 收紧按钮视觉高度，同时保留约 40px 的桌面点击区。
                minimumSize: const Size(0, 38),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                backgroundColor: online
                    ? scheme.primaryContainer.withValues(alpha: .6)
                    : theme.appColors.panelSurface,
                foregroundColor: online
                    ? scheme.onPrimaryContainer
                    : scheme.onSurfaceVariant,
                side: BorderSide(
                  color: online ? Colors.transparent : scheme.outlineVariant,
                ),
                shape: const RoundedRectangleBorder(
                  borderRadius: AppThemeSizes.radiusMedium,
                ),
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
              child: LayoutBuilder(builder: _buildActionContent),
            ),
          ),
        ),
        const SizedBox(width: 4),
        IconButton(
          tooltip: '${context.l10n.t('deviceActions')} · $name',
          onPressed: onMore,
          visualDensity: VisualDensity.standard,
          constraints: const BoxConstraints.tightFor(width: 40, height: 40),
          padding: const EdgeInsets.all(6),
          style: IconButton.styleFrom(
            shape: const RoundedRectangleBorder(
              borderRadius: AppThemeSizes.radiusMedium,
            ),
            foregroundColor: scheme.onSurfaceVariant,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          icon: const Icon(LucideIcons.ellipsis, size: 18),
        ),
      ],
    );
  }

  Widget _buildActionContent(BuildContext context, BoxConstraints constraints) {
    // 双列窄窗还要留出更多菜单的点击区，避免将投屏文字缩成难以辨认的小字。
    final iconOnly = online && constraints.maxWidth < 56;
    final showIcon = MediaQuery.sizeOf(context).width > 490;
    final icon = busy
        ? const SizedBox.square(
            dimension: 14,
            child: CircularProgressIndicator(strokeWidth: 1.5),
          )
        : Icon(actionIcon, size: iconOnly ? 16 : 14);
    if (iconOnly) return Tooltip(message: actionLabel, child: icon);

    final label = Text(
      actionLabel,
      textAlign: TextAlign.center,
      maxLines: online ? 1 : null,
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (busy || showIcon) ...[icon, const SizedBox(width: 4)],
        // 投屏文案按剩余宽度单行适配，离线诊断长文案允许自然换行。
        Flexible(
          child: online
              ? FittedBox(fit: BoxFit.scaleDown, child: label)
              : label,
        ),
      ],
    );
  }
}
