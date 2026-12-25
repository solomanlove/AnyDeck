part of '../dashboard_screen.dart';

/// 返回与标签管理共用顶部固定行，窄侧栏仅保留图标和提示。
class _RailBackToDevices extends StatelessWidget {
  const _RailBackToDevices({
    required this.isNarrow,
    required this.onPressed,
    required this.onManage,
  });

  final bool isNarrow;
  final VoidCallback onPressed;
  final VoidCallback onManage;

  static const double _buttonHeight = 36;
  static const double _bottomGap = 8;
  static const double slotHeight = _buttonHeight + _bottomGap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = context.l10n.t('backToDevices');
    const arrow = Icon(Icons.arrow_back, size: 18);
    const shape = RoundedRectangleBorder(
      borderRadius: AppThemeSizes.radiusMedium,
    );
    final inset = isNarrow ? 4.0 : 12.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 0, inset, _bottomGap),
      child: SizedBox(
        height: _buttonHeight,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Tooltip(
                message: label,
                excludeFromSemantics: !isNarrow,
                child: OutlinedButton(
                  onPressed: onPressed,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: theme.navigationForeground,
                    backgroundColor: theme.colorScheme.surface,
                    side: BorderSide(color: theme.colorScheme.outlineVariant),
                    padding: EdgeInsets.symmetric(horizontal: isNarrow ? 0 : 4),
                    shape: shape,
                  ),
                  child: isNarrow
                      ? arrow
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            arrow,
                            const SizedBox(width: 5),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            SizedBox(
              width: isNarrow ? 32 : _buttonHeight,
              child: IconButton(
                tooltip: context.l10n.t('deviceTabsManage'),
                onPressed: onManage,
                icon: const Icon(Icons.tune_rounded, size: 19),
                style: IconButton.styleFrom(
                  shape: shape,
                  padding: EdgeInsets.zero,
                  foregroundColor: theme.navigationForeground,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 左侧导航顶部身份区：选中设备时替换 App logo，同时保留返回设备管理的点击入口。
class _RailIdentity extends ConsumerWidget {
  const _RailIdentity({
    required this.selectedDevice,
    required this.registeredDevices,
    required this.isNarrow,
  });

  final DiscoveredDevice? selectedDevice;
  final List<RegisteredDevice> registeredDevices;
  final bool isNarrow;

  /// 窄侧栏身份入口的点击区域，同时供侧栏计算可见工具数量。
  static const double narrowExtent = 50;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final device = selectedDevice;
    if (device == null) {
      return _buildAppIdentity(context);
    }

    final matchedDevice = registeredDevices.firstWhere(
      (registeredDevice) => registeredDevice.id == device.id,
      orElse: () => RegisteredDevice(
        id: device.id,
        status: device.status,
        model: device.model,
        product: device.product,
        transportId: device.transportId,
        isOnline: device.isOnline,
        serial: device.id,
        isIos: device.isIos,
        isHarmony: device.isHarmony,
        iosConnectionTypes: device.iosConnectionTypes,
      ),
    );
    // 与设备列表复用别名和商品名优先级，概览回写缓存后直接更新侧栏。
    final displayName = DeviceListPresentation.name(
      matchedDevice,
      ref.watch(
        cachedDeviceIdentity(matchedDevice).select((identity) => identity.name),
      ),
    );
    final mirrorAudioEnabled = ref.watch(
      appSettingsProvider.select((settings) => settings.mirrorAudioEnabled),
    );
    final sdkVersion = ref.watch(deviceSdkVersionProvider(device.id)) ?? 0;
    // 与头像共用实时连接状态，避免离线设备保留的 SDK 和转发偏好触发红点。
    final isAudioForwarded = matchedDevice.isOnline &&
        !matchedDevice.isIos &&
        !matchedDevice.isHarmony &&
        sdkVersion >= 30 &&
        mirrorAudioEnabled;
    final isNetwork = matchedDevice.isNetwork;
    final isUnknown = matchedDevice.isIos && matchedDevice.iosConnectionTypes.isEmpty;
    final connectionLabel = isUnknown
        ? context.l10n.t('connectionUnknown')
        : matchedDevice.hasIosNetworkConnection && matchedDevice.hasUsbConnection
            ? context.l10n.t('connectionUsbAndNetwork')
            : isNetwork ? 'Wi-Fi' : 'USB';

    final avatar = DeviceStatusAvatar(
      device: matchedDevice,
      size: 36,
      showTooltip: false,
    );
    final identity = isNarrow
        ? SizedBox.square(dimension: narrowExtent, child: Center(child: avatar))
        : SizedBox(
            height: 38,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  avatar,
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      height: 1.2,
                                    ),
                              ),
                            ),
                            if (isAudioForwarded) ...[
                              const SizedBox(width: 4),
                              Tooltip(
                                message: context.l10n.t('audioForwardingTooltip'),
                                child: Container(
                                  width: 6,
                                  height: 6,
                                  decoration: const BoxDecoration(
                                    color: Colors.red,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Icon(
                              isUnknown ? Icons.help_outline : isNetwork ? Icons.wifi : Icons.usb,
                              size: 14,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              connectionLabel,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w500,
                                    height: 1.2,
                                  ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );

    return Tooltip(
      message: '$displayName · $connectionLabel (${context.l10n.t('devices')})',
      child: identity,
    );
  }

  Widget _buildAppIdentity(BuildContext context) {
    final double size = isNarrow ? narrowExtent : 36.0;
    final radius = size == 36 ? 8.0 : 12.0;
    final avatar = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: const Image(image: AssetImage(AppIcons.appLogo)),
      ),
    );

    if (isNarrow) {
      return avatar;
    }

    return SizedBox(
      height: 38,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            avatar,
            const SizedBox(width: 10),
            Expanded(
              // 两行文案作为整体与 Logo 居中，不增加身份区高度。
              child: Column(
                key: const ValueKey('app-identity-labels'),
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.l10n.t('appTitle'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.2),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    context.l10n.t('appTagline'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontSize: 11,
                      height: 1.2,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
