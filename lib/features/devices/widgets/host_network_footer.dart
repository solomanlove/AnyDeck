import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/widget/app_toast.dart';
import '../../../app/window/widget/desktop_workspace_surface.dart';
import '../../../core/network/host_network_info.dart';
import '../../../core/providers/host_network_provider.dart';
import '../../console/controller/console_dock_controller.dart';
import '../../diagnostics/widgets/services_diagnostics_button.dart';

/// 全局底部状态栏：左侧 Wi-Fi 名称与本机 IP，右侧统一服务诊断入口。
///
/// 复用主机网络快照，点击电脑图标刷新，仅在用户主动授权时请求权限。
/// 放在 ConsoleDock 外侧，设备视图切换及控制台展开时位置保持不变。
class HostNetworkFooter extends ConsumerWidget {
  const HostNetworkFooter({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final network = ref.watch(hostNetworkProvider);
    final info = network.asData?.value;
    final theme = Theme.of(context);
    final foreground = theme.colorScheme.onSurfaceVariant;
    final address = info?.address?.ipv4;
    final ssid = info?.verifiedWifiSsid ?? info?.ssid;
    final placeholder = context.l10n.t(
      network.isLoading ? 'hostNetworkLoading' : 'deviceWorkspaceMissingIp',
    );
    final footer = Container(
      key: const Key('hostNetworkFooter'),
      constraints: const BoxConstraints(minHeight: 34),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: DefaultTextStyle(
        style: theme.textTheme.bodySmall!.copyWith(
          fontSize: 11,
          color: foreground,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final host = Wrap(
              spacing: 5,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                // 长名称与电脑图标一起布局，窄窗口下让地址换行。
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: context.l10n.t('hostNetworkRefresh'),
                      onPressed: network.isLoading
                          ? null
                          : () => ref
                                .read(hostNetworkProvider.notifier)
                                .refresh(),
                      style: _statusIconStyle(foreground),
                      icon: const Icon(Icons.laptop_mac_outlined, size: 14),
                    ),
                    if (ssid != null && ssid.trim().isNotEmpty) ...[
                      const SizedBox(width: 5),
                      Flexible(
                        child: _selectableNetworkValue(
                          Text(
                            ssid,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (info?.wifiStatus == HostWifiStatus.permissionRequired)
                  TextButton(
                    onPressed: () => ref
                        .read(hostNetworkProvider.notifier)
                        .refresh(requestWifiAccess: true),
                    style: TextButton.styleFrom(
                      foregroundColor: foreground,
                      minimumSize: const Size(0, 28),
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      textStyle: DefaultTextStyle.of(context).style,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(context.l10n.t('hostWifiReadName')),
                  ),
                Semantics(
                  container: true,
                  child: _selectableNetworkValue(
                    Text(
                      address ?? placeholder,
                      key: const Key('hostNetworkAddress'),
                      style: TextStyle(fontSize: 11, color: foreground),
                    ),
                  ),
                ),
                IconButton(
                  key: const Key('copyHostIp'),
                  tooltip: context.l10n.t('deviceWorkspaceCopyIp'),
                  onPressed: address == null
                      ? null
                      : () async {
                          try {
                            await Clipboard.setData(
                              ClipboardData(text: address),
                            );
                            if (context.mounted) {
                              AppToast.show(
                                context,
                                context.l10n.t('copySuccess'),
                              );
                            }
                          } catch (error) {
                            if (context.mounted) {
                              AppToast.show(
                                context,
                                '${context.l10n.t('error')}: $error',
                                isError: true,
                              );
                            }
                          }
                        },
                  style: _statusIconStyle(foreground),
                  icon: const Icon(Icons.copy_outlined, size: 13),
                ),
              ],
            );
            final diagnostics = ServicesDiagnosticsButton(
              foregroundColor: foreground,
            );
            if (constraints.maxWidth <
                440 * MediaQuery.textScalerOf(context).scale(1)) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  host,
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      IconButton(
                        tooltip: context.l10n.t('console'),
                        style: _statusIconStyle(foreground),
                        onPressed: ref
                            .read(consoleDockProvider.notifier)
                            .toggle,
                        icon: const Icon(Icons.article_outlined, size: 14),
                      ),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: diagnostics,
                        ),
                      ),
                    ],
                  ),
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: host),
                const SizedBox(width: 8),
                diagnostics,
              ],
            );
          },
        ),
      ),
    );
    // 所有右侧页面底栏与一级标题栏共用背景材质，避免主色染色。
    return DesktopWorkspaceSurface(
      child: IconTheme.merge(
        data: IconThemeData(color: foreground),
        child: footer,
      ),
    );
  }

  ButtonStyle _statusIconStyle(Color foreground) => IconButton.styleFrom(
    foregroundColor: foreground,
    minimumSize: const Size(24, 28),
    maximumSize: const Size(28, 28),
    padding: EdgeInsets.zero,
    iconSize: 14,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );
}

/// 动态网络值使用普通文本语义，避免 macOS 将更新当作开始编辑。
/// 文字仍支持鼠标拖选和快捷键复制，Tab 导航直接移到操作按钮。
Widget _selectableNetworkValue(Text text) =>
    ExcludeFocusTraversal(child: SelectionArea(child: text));
