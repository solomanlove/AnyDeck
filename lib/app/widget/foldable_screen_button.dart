import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/foldable/foldable_screen_controller.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';
import '../window/mirror/mirror_toolbar_button.dart';
import 'app_toast.dart';

/// Android 控制页与整机投屏共用的内外屏切换入口。
///
/// [deviceId] 为当前在线的 ADB transport。控制页用 [FoldableScreenButton.control]
/// 展示目标屏幕，整机投屏用 [FoldableScreenButton.mirror] 展示紧凑图标。
/// 点击切到另一块屏，长按恢复自动；设备探测与请求回收由 Provider 管理。
class FoldableScreenButton extends ConsumerWidget {
  const FoldableScreenButton.control({super.key, required this.deviceId})
    : _control = true;

  const FoldableScreenButton.mirror({super.key, required this.deviceId})
    : _control = false;

  final String deviceId;
  final bool _control;

  NotifierProvider<FoldableScreenController, FoldableScreenUiState>
  get _provider => _control
      ? controlFoldableScreenProvider(deviceId)
      : foldableScreenProvider(deviceId);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(_provider);
    final screen = state.snapshot?.currentScreen;
    if (screen == null) return const SizedBox.shrink();

    final automatic =
        state.mode == FoldableScreenMode.automatic &&
        state.snapshot?.hasOverride != true;
    final current = context.l10n.t(
      screen == FoldableScreen.inner
          ? 'foldableScreenInner'
          : 'foldableScreenOuter',
    );
    final target = context.l10n.t(
      screen == FoldableScreen.inner
          ? 'foldableScreenOuter'
          : 'foldableScreenInner',
    );
    final tooltip = state.isBusy
        ? context.l10n.t('foldableScreenSwitching')
        : context.l10n
              .t(
                automatic
                    ? 'foldableScreenAutomaticTooltip'
                    : 'foldableScreenManualTooltip',
              )
              .replaceAll('{current}', current)
              .replaceAll('{target}', target);
    final message = state.error == null || state.isBusy
        ? tooltip
        : '$tooltip\n${context.l10n.t(_errorKey(state.error!))}';
    final color = _control
        ? null
        : Theme.of(context).appColors.toolbarForeground;
    final size = _control ? 18.0 : MirrorToolIcon.size;
    final icon = screen == FoldableScreen.inner
        ? RotatedBox(
            quarterTurns: 1,
            child: Icon(
              _control ? Icons.tablet_android_outlined : MirrorToolIcons.tablet,
              key: const ValueKey('mirror-foldable-inner-icon'),
              color: color,
              size: size,
            ),
          )
        : Icon(
            _control ? Icons.smartphone : MirrorToolIcons.smartphone,
            key: const ValueKey('mirror-foldable-outer-icon'),
            color: color,
            size: size,
          );
    final badge = automatic && !state.isBusy
        ? Text(
            context.l10n.t('foldableScreenAutomaticBadge'),
            key: const ValueKey('mirror-foldable-automatic-badge'),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontSize: 8,
              fontWeight: FontWeight.w700,
            ),
          )
        : null;
    void toggle() => _perform(context, ref, restoreAutomatic: false);
    void restore() => _perform(context, ref, restoreAutomatic: true);

    if (_control) {
      return Tooltip(
        message: message,
        child: OutlinedButton.icon(
          key: const ValueKey('control-foldable-screen-toggle'),
          icon: state.isBusy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Stack(
                  clipBehavior: Clip.none,
                  children: [
                    icon,
                    if (badge != null)
                      Positioned(right: -3, bottom: -4, child: badge),
                  ],
                ),
          label: Text(
            context.l10n
                .t('controlSwitchScreen')
                .replaceAll('{target}', target),
          ),
          onPressed: state.isBusy ? null : toggle,
          onLongPress: state.isBusy ? null : restore,
        ),
      );
    }
    return MirrorToolbarButton(
      key: const ValueKey('mirror-foldable-screen-toggle'),
      icon: icon,
      badge: badge,
      tooltip: message,
      isLoading: state.isBusy,
      onPressed: toggle,
      onLongPress: restore,
    );
  }

  /// 等待设备状态回读完成后反馈结果，窗口关闭后的迟到结果不再显示提示。
  Future<void> _perform(
    BuildContext context,
    WidgetRef ref, {
    required bool restoreAutomatic,
  }) async {
    final controller = ref.read(_provider.notifier);
    final error = await (restoreAutomatic
        ? controller.restoreAutomatic()
        : controller.toggle());
    if (!context.mounted) return;
    if (error != null) {
      AppToast.show(context, context.l10n.t(_errorKey(error)), isError: true);
    } else if (restoreAutomatic) {
      AppToast.show(context, context.l10n.t('foldableScreenAutomaticRestored'));
    }
  }
}

/// 将设备层错误映射到统一文案，避免向用户暴露原始 ADB 输出。
String _errorKey(FoldableScreenError error) => switch (error) {
  FoldableScreenError.unsupported => 'foldableScreenUnavailable',
  FoldableScreenError.unavailable => 'foldableScreenUnavailable',
  FoldableScreenError.timeout => 'foldableScreenTimeout',
  FoldableScreenError.failed => 'foldableScreenFailed',
  FoldableScreenError.busyExternal => 'foldableScreenBusyExternal',
  FoldableScreenError.screenOff => 'foldableScreenOff',
  FoldableScreenError.recording => 'foldableScreenRecording',
};
