part of 'dashboard_update_dialog.dart';

/// 版本信息与下载操作固定在滚动区两侧。短说明按内容收紧，无正文时只展示状态。
class _UpdateDialogLayout extends StatelessWidget {
  const _UpdateDialogLayout({
    required this.title,
    required this.installed,
    required this.notes,
    required this.phase,
    required this.message,
    required this.percent,
    required this.linkError,
    required this.actions,
  });

  final String title;
  final String? installed;
  final Widget? notes;
  final UpdatePhase phase;
  final String? message;
  final int percent;
  final String? linkError;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      constraints: const BoxConstraints(maxWidth: 640, maxHeight: 620),
      insetPadding: const EdgeInsets.all(20),
      shape: const RoundedRectangleBorder(
        borderRadius: AppThemeSizes.radiusLarge,
      ),
      backgroundColor: theme.appColors.panelSurface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(theme),
          if (notes != null) Flexible(child: notes!),
          _footer(theme),
        ],
      ),
    );
  }

  Widget _header(ThemeData theme) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 20, 24, 18),
    child: Row(
      children: [
        const ClipRRect(
          borderRadius: AppThemeSizes.radiusNavigation,
          child: AppAssetImage(AppIcons.appLogo, width: 44, height: 44),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                namesRoute: true,
                child: Text(
                  title,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (installed != null) ...[
                const SizedBox(height: 4),
                Text(
                  installed!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );

  Widget _footer(ThemeData theme) {
    final downloading =
        phase == UpdatePhase.connecting || phase == UpdatePhase.downloading;
    final buttons = Wrap(
      alignment: WrapAlignment.end,
      spacing: 8,
      runSpacing: 4,
      children: actions,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 14),
      child: downloading
          ? Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(message!, style: theme.textTheme.labelLarge),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        minHeight: 6,
                        borderRadius: AppThemeSizes.radiusSmall,
                        value: percent == 0 ? null : percent / 100,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 20),
                buttons,
              ],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (message != null) _status(theme),
                if (linkError != null)
                  SelectableText(
                    linkError!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                if (message != null || linkError != null)
                  const SizedBox(height: 10),
                buttons,
              ],
            ),
    );
  }

  Widget _status(ThemeData theme) {
    final scheme = theme.colorScheme;
    final (icon, color) = switch (phase) {
      UpdatePhase.ready => (
        Icons.check_circle_rounded,
        theme.appColors.success,
      ),
      UpdatePhase.checkFailed ||
      UpdatePhase.downloadFailed ||
      UpdatePhase.installFailed => (Icons.error_outline_rounded, scheme.error),
      UpdatePhase.paused => (
        Icons.pause_circle_outline_rounded,
        scheme.onSurfaceVariant,
      ),
      _ => (Icons.info_outline_rounded, scheme.onSurfaceVariant),
    };
    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            message!,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
