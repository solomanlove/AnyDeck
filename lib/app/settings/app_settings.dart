import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../core/device_groups/device_group.dart';
import '../../core/nearby_share/share_local_name.dart';
import '../shortcuts/main_window_hot_key.dart';
import '../shortcuts/mirror_shortcut.dart';
import '../shortcuts/window_shortcut.dart';
import '../theme/app_theme_color.dart';

export '../theme/app_theme_color.dart';

/// 本地字符串表支持的用户可选语言。
enum AppLanguage {
  zh('zh'),
  en('en');

  const AppLanguage(this.code);

  final String code;

  /// MaterialApp 使用的 Locale。
  Locale get locale => Locale(code);

  /// 当本地存储缺失或无法识别时，默认回退到中文。
  static AppLanguage fromCode(String? code) {
    return code == AppLanguage.en.code ? AppLanguage.en : AppLanguage.zh;
  }
}

/// 投屏调试图层的持久化标志，数值独立于显示顺序。
enum MirrorGuide {
  touches(1, 'mirrorTouches'),
  pointer(2, 'mirrorPointer'),
  bounds(4, 'mirrorBounds');

  const MirrorGuide(this.bit, this.label);
  final int bit;
  final String label;

  bool enabled(int mask) => (mask & bit) != 0;
}

/// 可持久化的应用级设置，控制语言和外观。
class AppSettings {
  static const defaultAirplayServerName = 'AnyDeck-AirPlay';
  static const defaultDlnaServerName = 'AnyDeck-DLNA';
  static const _legacyDlnaServerName = 'AnyDeck DLNA';

  /// 统一 DLNA 默认名称，同时保留用户设置的自定义名称。
  static String normalizeDlnaServerName(String? value) {
    final clean = value?.trim() ?? '';
    return clean.isEmpty || clean == _legacyDlnaServerName
        ? defaultDlnaServerName
        : clean;
  }

  const AppSettings({
    this.language = AppLanguage.zh,
    this.themeMode = ThemeMode.system,
    this.themeColor = AppThemeColor.green,
    this.scrcpyAlwaysOnTop = true,
    this.mirrorControlsAlwaysVisible = false,
    this.mirrorGuides = 0,
    this.mirrorInputSync = true,
    this.mirrorVideoBitrate = 8000000,
    this.mirrorMaxSize = 1080,
    this.mirrorAudioEnabled = true,
    this.iosMirrorAudioEnabled = true,
    this.airplayServerName = defaultAirplayServerName,
    this.hideReceiverTitlebarOnBlur = true,
    this.dlnaServerName = defaultDlnaServerName,
    this.defaultAirplayReceiverName = defaultAirplayServerName,
    this.defaultDlnaReceiverName = defaultDlnaServerName,
    this.airplayConflictName = '',
    this.dlnaConflictName = '',
    this.screenshotSavePath = '',
    this.autoIdentifyForegroundApp = false,
    this.autoIdentifyInterval = 3,
    this.forceHostRecording = false,
    this.autoPowerOffScreen = false,
    bool deviceConnectNotification = true,
    List<DeviceGroupPlatform>? connectionNotificationPlatforms,
    this.notificationBodyPreview = true,
    this.harmonyShareNotifications = true,
    this.harmonyShareReceiveDirectory = '',
    this.harmonyShareLocalName = ShareLocalName.defaultName,
    this.harmonyShareDirectMode = false,
    this.automaticUpdates = true,
    this.launchAtStartup = false,
    this.showWindowShortcutKey = '1',
    this.mainWindowShortcut,
    this.hotKeyRegistrationFailed = false,
    this.windowShortcuts = const WindowShortcutSettings(),
    this.mirrorShortcuts = const MirrorShortcutSettings(),
    this.developerModeEnabled = false,
    this.toolPaths = const {},
  }) : connectionNotificationPlatforms = connectionNotificationPlatforms ??
            (deviceConnectNotification ? DeviceGroupPlatform.values : const []);

  final AppLanguage language;
  final ThemeMode themeMode;
  /// 界面强调色，与明暗模式及成功、警告等状态色独立。
  final AppThemeColor themeColor;
  final bool scrcpyAlwaysOnTop;
  final bool mirrorControlsAlwaysVisible;
  /// 本地投屏调试图层，默认全部关闭。
  final int mirrorGuides;
  /// 允许投屏画面接收电脑输入法确认的文字，独立于剪贴板自动同步。
  final bool mirrorInputSync;
  final int mirrorVideoBitrate;
  final int mirrorMaxSize;
  final bool mirrorAudioEnabled;
  final bool iosMirrorAudioEnabled;
  final String airplayServerName;
  final bool hideReceiverTitlebarOnBlur;
  final String dlnaServerName;
  /// 本机自动生成的名称，供清空和恢复默认使用，不覆盖用户自定义名称。
  final String defaultAirplayReceiverName;
  final String defaultDlnaReceiverName;
  /// 根据重名记录生成的后备名，空字符串表示当前配置没有重名记录。
  final String airplayConflictName;
  final String dlnaConflictName;
  final String screenshotSavePath;
  final bool autoIdentifyForegroundApp;
  final int autoIdentifyInterval;
  final bool forceHostRecording;
  final bool autoPowerOffScreen;
  /// 平台开关独立保存。旧调用传入的总开关只用于初始化，诊断页读取汇总状态。
  final List<DeviceGroupPlatform> connectionNotificationPlatforms;
  bool get deviceConnectNotification => connectionNotificationPlatforms.isNotEmpty;
  final bool notificationBodyPreview;
  /// 鸿蒙互联通知独立开关；系统权限仍需用户授权。
  final bool harmonyShareNotifications;
  /// 空字符串表示 Downloads，传输时创建独立子目录。
  final String harmonyShareReceiveDirectory;
  /// 新会话使用的本机名称，与 Core 的 UTF-8 长度规则保持一致。
  final String harmonyShareLocalName;
  /// 手动允许连接手机 WLAN；默认关闭，使用现有 LAN 链路。
  final bool harmonyShareDirectMode;
  /// 允许首页自动检查并下载更新，安装仍需用户确认。
  final bool automaticUpdates;
  final bool launchAtStartup;
  /// 显示主窗口的快捷键字符（兼容旧版单字符配置）
  final String showWindowShortcutKey;
  /// 完整主窗口快捷键；缺失时兼容旧的单字符设置。
  final KeyboardShortcutBinding? mainWindowShortcut;
  /// 启动时系统拒绝注册，保留原配置并在设置页提示。
  final bool hotKeyRegistrationFailed;
  /// 关闭窗口、打开设置和退出软件的完整组合键。
  final WindowShortcutSettings windowShortcuts;
  KeyboardShortcutBinding get mainWindowBinding {
    if (mainWindowShortcut != null) return mainWindowShortcut!;
    final legacyKey = showWindowShortcutKey.isEmpty
        ? '1'
        : showWindowShortcutKey[0].toLowerCase();
    if (legacyKey == '1') return MainWindowHotKey.defaultBinding;
    return KeyboardShortcutBinding.primary(
      LogicalKeyboardKey(legacyKey.codeUnitAt(0)),
    );
  }
  /// 投屏操作的按键覆盖项，未覆盖时使用目录中的默认组合键。
  final MirrorShortcutSettings mirrorShortcuts;
  /// 是否已开启开发者选项
  final bool developerModeEnabled;
  /// 核心 CLI 的用户覆盖路径，缺失项继续使用自动解析。
  final Map<String, String> toolPaths;

  /// 按实际作用范围检查组合冲突：通用操作同时覆盖主窗口和投屏窗口。
  String? shortcutConflict(
    KeyboardShortcutBinding binding, {
    WindowShortcut? windowAction,
    MirrorShortcut? mirrorAction,
  }) {
    if (!binding.isEnabled) return null;
    for (final action in WindowShortcut.values) {
      if (action != windowAction && windowShortcuts.bindingFor(action) == binding) {
        return action.labelKey;
      }
    }
    final global = MainWindowHotKey.isGlobal(binding);
    if ((windowAction != null || (mirrorAction != null && global)) &&
        mainWindowBinding == binding) {
      return 'mainWindowShortcut';
    }
    if (windowAction != null || mirrorAction != null || global) {
      for (final action in MirrorShortcut.values) {
        if (action != mirrorAction && mirrorShortcuts.bindingFor(action) == binding) {
          return action.labelKey;
        }
      }
    }
    return null;
  }

  /// 创建新的不可变设置对象，未指定字段沿用当前值。
  AppSettings copyWith({
    AppLanguage? language,
    ThemeMode? themeMode,
    AppThemeColor? themeColor,
    bool? scrcpyAlwaysOnTop,
    bool? mirrorControlsAlwaysVisible,
    int? mirrorGuides,
    bool? mirrorInputSync,
    int? mirrorVideoBitrate,
    int? mirrorMaxSize,
    bool? mirrorAudioEnabled,
    bool? iosMirrorAudioEnabled,
    String? airplayServerName,
    bool? hideReceiverTitlebarOnBlur,
    String? dlnaServerName,
    String? defaultAirplayReceiverName,
    String? defaultDlnaReceiverName,
    String? airplayConflictName,
    String? dlnaConflictName,
    String? screenshotSavePath,
    bool? autoIdentifyForegroundApp,
    int? autoIdentifyInterval,
    bool? forceHostRecording,
    bool? autoPowerOffScreen,
    List<DeviceGroupPlatform>? connectionNotificationPlatforms,
    bool? notificationBodyPreview,
    bool? harmonyShareNotifications,
    String? harmonyShareReceiveDirectory,
    String? harmonyShareLocalName,
    bool? harmonyShareDirectMode,
    bool? automaticUpdates,
    bool? launchAtStartup,
    String? showWindowShortcutKey,
    KeyboardShortcutBinding? mainWindowShortcut,
    bool? hotKeyRegistrationFailed,
    WindowShortcutSettings? windowShortcuts,
    MirrorShortcutSettings? mirrorShortcuts,
    bool? developerModeEnabled,
    Map<String, String>? toolPaths,
  }) {
    return AppSettings(
      language: language ?? this.language,
      themeMode: themeMode ?? this.themeMode,
      themeColor: themeColor ?? this.themeColor,
      scrcpyAlwaysOnTop: scrcpyAlwaysOnTop ?? this.scrcpyAlwaysOnTop,
      mirrorControlsAlwaysVisible:
          mirrorControlsAlwaysVisible ?? this.mirrorControlsAlwaysVisible,
      mirrorGuides: mirrorGuides ?? this.mirrorGuides,
      mirrorInputSync: mirrorInputSync ?? this.mirrorInputSync,
      mirrorVideoBitrate: mirrorVideoBitrate ?? this.mirrorVideoBitrate,
      mirrorMaxSize: mirrorMaxSize ?? this.mirrorMaxSize,
      mirrorAudioEnabled: mirrorAudioEnabled ?? this.mirrorAudioEnabled,
      iosMirrorAudioEnabled:
          iosMirrorAudioEnabled ?? this.iosMirrorAudioEnabled,
      airplayServerName: airplayServerName ?? this.airplayServerName,
      hideReceiverTitlebarOnBlur:
          hideReceiverTitlebarOnBlur ?? this.hideReceiverTitlebarOnBlur,
      dlnaServerName: dlnaServerName ?? this.dlnaServerName,
      defaultAirplayReceiverName: defaultAirplayReceiverName ?? this.defaultAirplayReceiverName,
      defaultDlnaReceiverName: defaultDlnaReceiverName ?? this.defaultDlnaReceiverName,
      airplayConflictName: airplayConflictName ?? this.airplayConflictName,
      dlnaConflictName: dlnaConflictName ?? this.dlnaConflictName,
      screenshotSavePath: screenshotSavePath ?? this.screenshotSavePath,
      autoIdentifyForegroundApp: autoIdentifyForegroundApp ?? this.autoIdentifyForegroundApp,
      autoIdentifyInterval: autoIdentifyInterval ?? this.autoIdentifyInterval,
      forceHostRecording: forceHostRecording ?? this.forceHostRecording,
      autoPowerOffScreen: autoPowerOffScreen ?? this.autoPowerOffScreen,
      connectionNotificationPlatforms:
          connectionNotificationPlatforms ?? this.connectionNotificationPlatforms,
      notificationBodyPreview: notificationBodyPreview ?? this.notificationBodyPreview,
      harmonyShareNotifications: harmonyShareNotifications ?? this.harmonyShareNotifications,
      harmonyShareReceiveDirectory: harmonyShareReceiveDirectory ?? this.harmonyShareReceiveDirectory,
      harmonyShareLocalName: harmonyShareLocalName ?? this.harmonyShareLocalName,
      harmonyShareDirectMode: harmonyShareDirectMode ?? this.harmonyShareDirectMode,
      automaticUpdates: automaticUpdates ?? this.automaticUpdates,
      launchAtStartup: launchAtStartup ?? this.launchAtStartup,
      showWindowShortcutKey: showWindowShortcutKey ?? this.showWindowShortcutKey,
      mainWindowShortcut: mainWindowShortcut ?? this.mainWindowShortcut,
      hotKeyRegistrationFailed: hotKeyRegistrationFailed ?? this.hotKeyRegistrationFailed,
      windowShortcuts: windowShortcuts ?? this.windowShortcuts,
      mirrorShortcuts: mirrorShortcuts ?? this.mirrorShortcuts,
      developerModeEnabled: developerModeEnabled ?? this.developerModeEnabled,
      toolPaths: toolPaths ?? this.toolPaths,
    );
  }
}
