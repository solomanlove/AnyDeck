import 'tables/app_l10n_settings.dart';
import 'tables/app_l10n_tool_path_impact.dart';
import 'tables/app_l10n_local_logs.dart';
import 'tables/app_l10n_feedback.dart';
import 'tables/app_l10n_devices_control.dart';
import 'tables/app_l10n_android_control.dart';
import 'tables/app_l10n_apps_files_logcat.dart';
import 'tables/app_l10n_app_data.dart';
import 'tables/app_l10n_overview_terminal_emulators.dart';
import 'tables/app_l10n_system_versions.dart';
import 'tables/app_l10n_tools_mirror.dart';
import 'tables/app_l10n_ios_tools.dart';
import 'tables/app_l10n_ios_processes.dart';
import 'tables/app_l10n_usage.dart';
import 'tables/app_l10n_apk.dart';
import 'tables/app_l10n_messages.dart';
import 'tables/app_l10n_emulator_config.dart';
import 'tables/app_l10n_host_network.dart';
import 'tables/app_l10n_device_connections.dart';
import 'tables/app_l10n_harmony_wireless.dart';
import 'tables/app_l10n_huawei_share.dart';
import 'tables/app_l10n_device_share.dart';
import 'tables/app_l10n_virtual_camera.dart';
import 'tables/app_l10n_autostart.dart';
import 'tables/app_l10n_theme.dart';
import 'tables/app_l10n_device_workspace.dart';
import 'tables/app_l10n_device_groups.dart';
import 'tables/app_l10n_service_diagnostics.dart';
import 'tables/app_l10n_mcp_audit.dart';

/// 全部 UI 文案字符串表。Widget 直接按 key 访问，key 应保持稳定。
///
/// 注意：
/// 1. 新增文案时不要修改既有 key 名称，否则现有 context.l10n.t('key') 调用会回退为 key 本身。
/// 2. 同一个 key 只允许放在一个模块表中；Map spread 后面的值会覆盖前面的值。
/// 3. zh/en 必须同步补齐，避免英文缺失时长期依赖中文 fallback。
///
/// 轻量测试：
/// 1. dart format lib/app/l10n
/// 2. flutter analyze
const localizedValues = {
  'zh': {
    ...settingsZh,
    ...toolPathImpactZh,
    ...localLogsZh,
    ...feedbackZh,
    ...devicesControlZh,
    ...androidControlZh,
    ...appsFilesLogcatZh,
    ...appDataZh,
    ...overviewTerminalEmulatorsZh,
    ...systemVersionsZh,
    ...toolsMirrorZh,
    ...iosToolsZh,
    ...iosProcessesZh,
    ...usageZh,
    ...apkZh,
    ...messagesZh,
    ...emulatorConfigZh,
    ...hostNetworkZh,
    ...deviceConnectionsZh,
    ...harmonyWirelessZh,
    ...huaweiShareZh,
    ...deviceShareZh,
    ...virtualCameraZh,
    ...autoStartZh,
    ...themeZh,
    ...deviceWorkspaceZh,
    ...deviceGroupsZh,
    ...serviceDiagnosticsZh,
    ...mcpAuditZh,
  },
  'en': {
    ...settingsEn,
    ...toolPathImpactEn,
    ...localLogsEn,
    ...feedbackEn,
    ...devicesControlEn,
    ...androidControlEn,
    ...appsFilesLogcatEn,
    ...appDataEn,
    ...overviewTerminalEmulatorsEn,
    ...systemVersionsEn,
    ...toolsMirrorEn,
    ...iosToolsEn,
    ...iosProcessesEn,
    ...usageEn,
    ...apkEn,
    ...messagesEn,
    ...emulatorConfigEn,
    ...hostNetworkEn,
    ...deviceConnectionsEn,
    ...harmonyWirelessEn,
    ...huaweiShareEn,
    ...deviceShareEn,
    ...virtualCameraEn,
    ...autoStartEn,
    ...themeEn,
    ...deviceWorkspaceEn,
    ...deviceGroupsEn,
    ...serviceDiagnosticsEn,
    ...mcpAuditEn,
  },
};
