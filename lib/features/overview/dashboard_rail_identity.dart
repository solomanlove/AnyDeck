part of '../dashboard_screen.dart';

/// 设备工作区的固定返回入口，窄侧栏使用带目的地提示的箭头。
class _RailBackToDevices extends StatelessWidget {
  const _RailBackToDevices({required this.isNarrow, required this.onPressed});

  final bool isNarrow;
  final VoidCallback onPressed;

  static const double _buttonHeight = 36;
  static const double _bottomGap = 8;
  static const double slotHeight = _buttonHeight + _bottomGap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = context.l10n.t('backToDevices');
    const arrow = Icon(Icons.arrow_back, size: 18);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, _bottomGap),
      child: Tooltip(
        message: label,
        excludeFromSemantics: !isNarrow,
        child: SizedBox(
          height: _buttonHeight,
          child: OutlinedButton(
            onPressed: onPressed,
            style: OutlinedButton.styleFrom(
              foregroundColor: theme.navigationForeground,
              backgroundColor: theme.colorScheme.surface,
              side: BorderSide(color: theme.colorScheme.outlineVariant),
              padding: EdgeInsets.symmetric(horizontal: isNarrow ? 0 : 8),
              shape: const RoundedRectangleBorder(
                borderRadius: AppThemeSizes.radiusMedium,
              ),
            ),
            child: isNarrow
                ? arrow
                : Row(
                    children: [
                      arrow,
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
          ),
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
    final isAudioForwarded = sdkVersion >= 30 && mirrorAudioEnabled;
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
