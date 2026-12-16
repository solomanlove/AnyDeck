import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/app_theme_sizes.dart';
import '../../../core/device_share/device_share_models.dart';
import '../../../core/device_share/hosted_device_share.dart';
import '../../../core/device_share/joined_device_share.dart';

/// 保存的分享方规则；[active] 决定等待/连接状态，启停和删除由服务回调处理。
class DeviceShareProfileCard extends StatelessWidget {
  const DeviceShareProfileCard({
    super.key,
    required this.profile,
    required this.active,
    required this.busy,
    required this.onResume,
    required this.onStop,
    required this.onForget,
    this.expired = false,
  });
  final SavedDeviceShare profile;
  final HostedDeviceShare? active;
  final bool busy;
  final bool expired;
  final VoidCallback onResume, onStop, onForget;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final share = active;
    final deadline = share?.invitation.expiresAt;
    return _ShareCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DeviceName(profile.name),
          const SizedBox(height: 6),
          Text(
            l10n.t(
              share != null
                  ? share.connected
                        ? 'deviceShareInUse'
                        : 'deviceShareWaiting'
                  : profile.automaticallyPrepares
                  ? expired
                        ? 'deviceShareExpired'
                        : 'deviceShareAutoWaiting'
                  : 'deviceShareStopped',
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              _Detail(
                Icons.schedule_outlined,
                l10n.t(profile.lifetime.labelKey),
              ),
              if (profile.wifiSsid != null)
                _Detail(
                  Icons.wifi,
                  '${l10n.t('hostNetworkWifi')}: ${profile.wifiSsid}',
                ),
            ],
          ),
          if (deadline != null)
            Text(
              '${l10n.t('deviceShareExpiresAt')}: ${_date(context, deadline)}',
            ),
          if (share != null) ...[
            const SizedBox(height: 8),
            SelectableText(share.invitation.encode()),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (share != null) ...[
                OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () => Clipboard.setData(
                          ClipboardData(text: share.invitation.encode()),
                        ),
                  icon: const Icon(Icons.copy, size: 16),
                  label: Text(l10n.t('deviceShareCopy')),
                ),
                TextButton(
                  onPressed: busy ? null : onStop,
                  child: Text(l10n.t('deviceShareStop')),
                ),
              ] else
                OutlinedButton.icon(
                  onPressed: busy ? null : onResume,
                  icon: const Icon(Icons.share_outlined, size: 16),
                  label: Text(l10n.t('deviceShareStart')),
                ),
              if (share == null && profile.automaticallyPrepares)
                TextButton(
                  onPressed: busy ? null : onStop,
                  child: Text(l10n.t('deviceSharePauseAuto')),
                ),
              IconButton(
                onPressed: busy ? null : onForget,
                tooltip: l10n.t('deviceShareForgetRule'),
                icon: const Icon(Icons.delete_outline, size: 20),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 接收历史与当前连接共用记录；断开仅关闭连接，删除才移除保存的重连凭据。
class DeviceShareHistoryCard extends StatelessWidget {
  const DeviceShareHistoryCard({
    super.key,
    required this.entry,
    required this.connected,
    required this.busy,
    required this.onReconnect,
    required this.onDisconnect,
    required this.onForget,
  });
  final DeviceShareHistoryEntry entry;
  final JoinedDeviceShare? connected;
  final bool busy;
  final VoidCallback onReconnect, onDisconnect, onForget;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return _ShareCard(
      child: OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        overflowSpacing: 8,
        spacing: 12,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DeviceName(entry.invitation.name),
              const SizedBox(height: 6),
              _Detail(
                Icons.lan_outlined,
                '${entry.invitation.host}:${entry.invitation.port}',
              ),
              if (connected != null && entry.invitation.isHarmony)
                SelectableText('hdc -t ${connected!.deviceId} shell'),
              const SizedBox(height: 4),
              _Detail(
                Icons.history,
                '${l10n.t('deviceShareLastConnected')}: ${_date(context, entry.lastConnectedAt)}',
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (connected == null)
                OutlinedButton.icon(
                  onPressed: busy ? null : onReconnect,
                  icon: const Icon(Icons.refresh, size: 16),
                  label: Text(l10n.t('deviceShareReconnect')),
                )
              else
                TextButton(
                  onPressed: busy ? null : onDisconnect,
                  child: Text(l10n.t('deviceShareLeave')),
                ),
              IconButton(
                onPressed: busy ? null : onForget,
                tooltip: l10n.t('deviceShareForgetHistory'),
                icon: const Icon(Icons.delete_outline, size: 20),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _date(BuildContext context, DateTime timestamp) {
  final local = timestamp.toLocal();
  return '${MaterialLocalizations.of(context).formatShortDate(local)} '
      '${TimeOfDay.fromDateTime(local).format(context)}';
}

/// 共享规则与历史记录使用同一层级的背景和边框。
class _ShareCard extends StatelessWidget {
  const _ShareCard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border.all(
          color: colors.outlineVariant,
          width: AppThemeSizes.borderWidth,
        ),
        borderRadius: AppThemeSizes.radiusLarge,
      ),
      child: child,
    );
  }
}

/// 设备名称与辅助信息共用图标对齐方式，长文本可换行。
class _DeviceName extends StatelessWidget {
  const _DeviceName(this.name);
  final String name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _Detail(
      Icons.smartphone_outlined,
      name,
      style: theme.textTheme.titleSmall,
      iconColor: theme.colorScheme.primary,
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail(this.icon, this.text, {this.style, this.iconColor});
  final IconData icon;
  final String text;
  final TextStyle? style;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: iconColor ?? muted),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            text,
            style: style ?? theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ),
      ],
    );
  }
}
