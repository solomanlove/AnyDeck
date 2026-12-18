part of '../dashboard_screen.dart';

// 在线状态使用固定成功色，与主题装饰色分开。
const _overviewSuccess = AppPalette.primary;

/// 按窗口宽度组织设备摘要、重点指标和详细参数。
class DeviceOverviewContent extends StatelessWidget {
  const DeviceOverviewContent({
    super.key,
    required this.device,
    required this.overview,
    required this.onRefresh,
  });

  final DiscoveredDevice device;
  final DeviceOverview overview;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return _ToolTabScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _OverviewHeader(onRefresh: onRefresh),
          if (device.isIos && overview.iosDetails?.partial == true)
            Text(context.l10n.t('iosOverviewPartial')),
          const SizedBox(height: 12),
          _OverviewIdentityCard(device: device, overview: overview),
          const SizedBox(height: 12),
          _OverviewVersionCard(device: device, overview: overview),
          const SizedBox(height: 12),
          _OverviewResponsivePair(
            first: _OverviewCapacityCard(
              label: context.l10n.t('memory'),
              icon: CupertinoIcons.square_grid_2x2,
              value: device.isIos
                  ? _iosMemoryValue(context, overview)
                  : '${overview.memoryUsed} / ${overview.memory}',
              subtitle: device.isIos ? context.l10n.t('iosMemoryUnavailable') : null,
              deviceId: device.id,
              targetTab: 6,
            ),
            second: _OverviewCapacityCard(
              label: context.l10n.t('storageSpace'),
              icon: CupertinoIcons.archivebox,
              value: device.isIos ? _iosValue(context, overview.storage) : overview.storage,
              deviceId: device.id,
              targetTab: 3,
            ),
          ),
          const SizedBox(height: 12),
          _OverviewResponsivePair(
            first: _OverviewDetailCard(
              title: context.l10n.t('systemNetwork'),
              icon: CupertinoIcons.wifi,
              items: _systemNetworkItems(context),
            ),
            second: _OverviewDetailCard(
              title: context.l10n.t('screenDisplay'),
              icon: CupertinoIcons.tv,
              items: _screenItems(context),
            ),
          ),
        ],
      ),
    );
  }

}

/// 宽屏使用双列，窄屏自动堆叠，避免长设备参数被压缩。
class _OverviewResponsivePair extends StatelessWidget {
  const _OverviewResponsivePair({
    required this.first,
    required this.second,
  });

  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 720) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [first, const SizedBox(height: 12), second],
          );
        }
        final row = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: 12),
            Expanded(child: second),
          ],
        );
        return row;
      },
    );
  }
}

class _OverviewHeader extends StatelessWidget {
  const _OverviewHeader({required this.onRefresh});

  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            context.l10n.t('overviewTitle'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        IconButton.outlined(
          tooltip: context.l10n.t('refresh'),
          icon: const Icon(CupertinoIcons.refresh),
          onPressed: onRefresh,
        ),
      ],
    );
  }
}

/// 顶部只展示一次设备身份信息，避免与详情卡重复。
class _OverviewIdentityCard extends ConsumerWidget {
  const _OverviewIdentityCard({required this.device, required this.overview});

  final DiscoveredDevice device;
  final DeviceOverview overview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = [
      _OverviewIdentityData(
        icon: CupertinoIcons.device_phone_portrait,
        value: overview.name,
        secondary: device.isIos && overview.model != '-'
            ? overview.model
            : overview.brand,
      ),
      // Android 与 HarmonyOS 均保留独立型号，避免产品名称遮蔽硬件型号。
      if (!device.isIos &&
          overview.model != '-' &&
          overview.model.trim().isNotEmpty)
        _OverviewIdentityData(
          icon: CupertinoIcons.tag,
          label: context.l10n.t('model'),
          value: overview.model,
        ),
      _OverviewIdentityData(
        icon: CupertinoIcons.number_square,
        label: context.l10n.t('serial'),
        value: overview.serial,
      ),
      if (!device.isHarmony && overview.brand != 'Apple')
        _OverviewIdentityData(
          icon: CupertinoIcons.person_crop_square,
          label: context.l10n.t('androidId'),
          value: overview.androidId,
        ),
    ];

    return _OverviewSurface(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final chips = [
            if (device.isIos)
              _OverviewStatusChip(isOnline: device.isOnline)
            else
              _OverviewBatteryChip(
                battery: device.isOnline ? overview.battery : null,
              ),
            if (!device.isIos && !device.isHarmony)
              _OverviewRootChip(
                status: device.isOnline
                    ? ref.watch(deviceRootStatusProvider(device.id))
                    : null,
              ),
          ];
          final status = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: chips,
          );
          if (constraints.maxWidth < 720) {
            final fields = _OverviewIdentityGrid(items: items);
            // 两列仍有足够空间时，状态栏与两排字段并列。
            if (constraints.maxWidth >= 600) {
              return Row(
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 180),
                    child: status,
                  ),
                  const SizedBox(height: 96, child: VerticalDivider(width: 25)),
                  Expanded(child: fields),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    for (final chip in chips) Flexible(child: chip),
                  ],
                ),
                const Divider(height: 17),
                // 极窄窗口下两列连图标和间距都放不下，改为每行展示一个字段。
                if (constraints.maxWidth < 210)
                  for (final item in items) _OverviewIdentityItem(data: item)
                else
                  fields,
              ],
            );
          }
          // 四列时从序列号和 Android ID 各让出一份给商品名，型号仍占四分之一。
          final weights = items.length == 4 ? const [10, 8, 7, 7] : null;
          return Row(
            children: [
              status,
              const SizedBox(width: 20),
              for (final (index, item) in items.indexed) ...[
                const SizedBox(height: 48, child: VerticalDivider(width: 25)),
                Expanded(
                  flex: weights?[index] ?? 1,
                  child: _OverviewIdentityItem(data: item),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _OverviewStatusChip extends StatelessWidget {
  const _OverviewStatusChip({required this.isOnline});

  final bool isOnline;

  @override
  Widget build(BuildContext context) {
    final color = isOnline
        ? _overviewSuccess
        : Theme.of(context).colorScheme.onSurfaceVariant;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            Text(
              context.l10n.t(isOnline ? 'deviceOnline' : 'deviceOffline'),
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 以中性灰展示 Android 设备的 su 授权检测结果，不把查询失败当作未 Root。
class _OverviewRootChip extends StatelessWidget {
  const _OverviewRootChip({required this.status});

  final AsyncValue<bool?>? status;

  @override
  Widget build(BuildContext context) {
    final isRooted = status?.value;
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    final label = status?.isLoading == true
        ? context.l10n.t('checkingRoot')
        : isRooted == null
        ? context.l10n.t('rootStatusUnknown')
        : context.l10n.t(isRooted ? 'rooted' : 'unrooted');
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Icon(
              isRooted == true
                  ? CupertinoIcons.lock_open_fill
                  : CupertinoIcons.lock_fill,
              size: 14,
              color: color,
            ),
            Text(
              label,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OverviewIdentityItem extends StatelessWidget {
  const _OverviewIdentityItem({required this.data});

  final _OverviewIdentityData data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () =>
          _copyOverviewValue(context, data.label ?? data.value, data.value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Row(
          children: [
            Icon(data.icon, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    data.value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (data.label != null || data.secondary != null)
                    Text(
                      data.label ?? data.secondary!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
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

/// 将 Android 版本拆为主版本与 API badge，其他系统保持原始版本文本。
class _OverviewVersionCard extends StatelessWidget {
  const _OverviewVersionCard({required this.device, required this.overview});

  final DiscoveredDevice device;
  final DeviceOverview overview;

  @override
  Widget build(BuildContext context) {
    final display = _VersionDisplay.parse(overview.androidVersion);
    final isApple = overview.brand == 'Apple';
    final label = device.isHarmony
        ? context.l10n.t('harmonyOsVersion')
        : isApple
        ? context.l10n.t('iosVersion')
        : context.l10n.t('androidVersion');
    final customOs = !device.isHarmony && !isApple
        ? (overview.customOs.isEmpty || overview.customOs == '-'
              ? context.l10n.t('customOsUnknown')
              : overview.customOs)
        : null;
    final deviceCode = !device.isHarmony &&
            !isApple &&
            overview.deviceCode.isNotEmpty &&
            overview.deviceCode != '-'
        ? overview.deviceCode
        : null;
    final isAndroid = !device.isHarmony && !isApple;

    return _OverviewHeroCard(
      icon: CupertinoIcons.device_phone_portrait,
      label: label,
      trailing: isAndroid || device.isHarmony
          ? AndroidVersionInfoIcon(
              currentVersion: overview.androidVersion,
              platform: device.isHarmony
                  ? PlatformDistributionType.harmony
                  : PlatformDistributionType.android,
            )
          : null,
      onTap: () => _copyOverviewValue(context, label, overview.androidVersion),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final valueStyle = Theme.of(context).textTheme.displaySmall?.copyWith(
            fontSize: constraints.maxWidth < 320 ? 30 : 40,
            fontWeight: FontWeight.w800,
            height: 1.05,
          );
          return Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 32,
            runSpacing: 12,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Text(display.version, style: valueStyle),
                  if (display.api != null) _OverviewBadge(text: display.api!),
                ],
              ),
              if (customOs != null)
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      customOs,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      context.l10n.t('customOs'),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              if (deviceCode != null)
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      deviceCode,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      context.l10n.t('deviceCodename'),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}
