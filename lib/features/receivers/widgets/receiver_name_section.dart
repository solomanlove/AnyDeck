import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/settings/app_settings_controller.dart';
import '../../../app/theme/app_theme_sizes.dart';
import '../../../core/airplay/airplay_server_service.dart';
import '../../../core/dlna/dlna_renderer_service.dart';
import '../../overview/widget/receiver_name_setting_field.dart';

/// 接收页与设置页共用的名称编辑区，优先展示已确认的实际广播名。
///
/// 在协议卡片使用 `ReceiverNameSection.airplay()` 或
/// `ReceiverNameSection.dlna(service: service)`。[service] 默认使用主接收服务。
/// 设置行已有标题，传入 `showLabel: false` 隐藏重复标签并限制提示宽度。
class ReceiverNameSection extends ConsumerWidget {
  const ReceiverNameSection.airplay({super.key, this.showLabel = true})
    : _airplay = true,
      service = null;

  const ReceiverNameSection.dlna({
    super.key,
    this.showLabel = true,
    this.service,
  }) : _airplay = false;

  final bool _airplay;
  final bool showLabel;
  final DlnaRendererService? service;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appSettingsProvider);
    final controller = ref.read(appSettingsProvider.notifier);
    final configured = _airplay
        ? settings.airplayServerName
        : settings.dlnaServerName;
    final conflict = _airplay
        ? settings.airplayConflictName
        : settings.dlnaConflictName;

    Widget editor(String? published, {bool pending = false}) {
      final theme = Theme.of(context);
      final effective = published ?? configured;
      // 已发布名可能属于改名前的活跃会话，只有匹配冲突记录才解释短码。
      String? hint;
      if (pending) {
        hint = 'receiverNamePending';
      } else if (conflict.isNotEmpty && effective == conflict) {
        hint = 'receiverNameConflict';
      } else if (_airplay && effective != configured) {
        hint = 'receiverNameNextStart';
      }
      // 设置页将重名说明贴在输入框下方，恢复默认按钮不占用提示宽度。
      final compactConflict = !showLabel && hint == 'receiverNameConflict';
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: compactConflict
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          if (showLabel) ...[
            Text(
              context.l10n.t('receiverName'),
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
          ],
          if (hint != null && !compactConflict) ...[
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: showLabel
                    ? double.infinity
                    : ReceiverNameSettingField.inputWidth,
              ),
              child: Text(
                context.l10n.t(hint),
                key: pending ? const Key('airplayNamePending') : null,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 6),
          ],
          ReceiverNameSettingField(
            value: configured,
            publishedName: published,
            defaultName: _airplay
                ? settings.defaultAirplayReceiverName
                : settings.defaultDlnaReceiverName,
            resetTooltip: context.l10n.t(
              _airplay ? 'iosAirplayNameReset' : 'androidDlnaNameReset',
            ),
            onChanged: _airplay
                ? controller.setAirplayServerName
                : controller.setDlnaServerName,
            onApplied: _airplay ? restartAirplayBroadcastIfIdle : null,
          ),
          if (compactConflict) ...[
            const SizedBox(height: 6),
            const _ReceiverNameConflictHint(),
          ],
        ],
      );
    }

    if (_airplay) {
      final status = ref.watch(
        airplaySessionProvider.select((session) {
          final running = session != null && session.isRunning;
          return (
            name: running && session.isPublished ? session.serverName : null,
            pending: running && !session.isPublished,
          );
        }),
      );
      return editor(status.name, pending: status.pending);
    }
    final dlna = service ?? DlnaRendererService.instance;
    return ListenableBuilder(
      listenable: dlna,
      builder: (_, _) => editor(dlna.isRunning ? dlna.serverName : null),
    );
  }
}

/// 同名已自动处理，轻量提示保留完整的局域网重名说明供悬停查看。
class _ReceiverNameConflictHint extends StatelessWidget {
  const _ReceiverNameConflictHint();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Tooltip(
      message: context.l10n.t('receiverNameConflict'),
      constraints: const BoxConstraints(maxWidth: 320),
      child: Container(
        width: ReceiverNameSettingField.inputWidth,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: colors.primary.withValues(alpha: 0.09),
          borderRadius: AppThemeSizes.radiusMedium,
        ),
        child: Row(
          children: [
            Icon(
              Icons.info_outline_rounded,
              size: 15,
              color: colors.onPrimaryContainer,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                context.l10n.t('receiverNameConflictShort'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onPrimaryContainer,
                  fontWeight: FontWeight.w500,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
