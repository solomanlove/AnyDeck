part of '../dashboard_screen.dart';

/// 常规、快捷键、通知、存储与支持的展示目录；不承担持久化逻辑。
extension _SettingsTabCatalog on _SettingsTab {
  List<SettingsItem> _catalogItems(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appSettingsProvider);
    final controller = ref.read(appSettingsProvider.notifier);
    final isZh = context.l10n.locale.languageCode == 'zh';
    final primary = Theme.of(context).colorScheme.primary;
    final notificationPlatforms = [
      for (final platform in DeviceGroupPlatform.values)
        context.l10n.t('startPlatform_${platform.name}'),
    ];
    return [
      SettingsItem(
        id: 'language',
        category: SettingsCategory.general,
        section: context.l10n.t('generalSettings'),
        title: context.l10n.t('language'),
        child: _buildSettingRow(
          context,
          label: context.l10n.t('language'),
          child: _buildDropdownSelector<AppLanguage>(
            context,
            alignMenu: true,
            compact: true,
            value: settings.language,
            items: [
              _DropdownOption(
                value: AppLanguage.zh,
                label: isZh ? '简体中文' : context.l10n.t('chinese'),
              ),
              _DropdownOption(
                value: AppLanguage.en,
                label: context.l10n.t('english'),
              ),
            ],
            onChanged: (lang) => controller.setLanguage(lang),
          ),
        ),
      ),
      SettingsItem(
        id: 'theme',
        category: SettingsCategory.general,
        section: context.l10n.t('generalSettings'),
        title: context.l10n.t('theme'),
        child: _buildSettingRow(
          context,
          label: context.l10n.t('theme'),
          child: _buildDropdownSelector<ThemeMode>(
            context,
            alignMenu: true,
            compact: true,
            value: settings.themeMode,
            items: [
              _DropdownOption(
                value: ThemeMode.light,
                label: context.l10n.t('themeLight'),
              ),
              _DropdownOption(
                value: ThemeMode.dark,
                label: context.l10n.t('themeDark'),
              ),
              _DropdownOption(
                value: ThemeMode.system,
                label: context.l10n.t('themeSystem'),
              ),
            ],
            onChanged: (mode) => controller.setThemeMode(mode),
          ),
        ),
      ),
      SettingsItem(
        id: 'themeColor',
        category: SettingsCategory.general,
        section: context.l10n.t('generalSettings'),
        title: context.l10n.t('themeColor'),
        description: context.l10n.t('themeColorDesc'),
        keywords: [
          context.l10n.t('themeColorKeywords'),
          for (final color in AppThemeColor.values)
            context.l10n.t(color.labelKey),
        ].join(' '),
        child: _buildSettingRow(
          context,
          label: context.l10n.t('themeColor'),
          subtitle: context.l10n.t('themeColorDesc'),
          child: _buildDropdownSelector<AppThemeColor>(
            context,
            alignMenu: true,
            compact: true,
            value: settings.themeColor,
            items: [
              for (final color in AppThemeColor.values)
                _DropdownOption(
                  value: color,
                  label: context.l10n.t(color.labelKey),
                  color: color.color,
                ),
            ],
            onChanged: (color) => controller.setThemeColor(color),
          ),
        ),
      ),
      if (Platform.isMacOS || Platform.isWindows)
        SettingsItem(
          id: 'launchAtStartup',
          category: SettingsCategory.general,
          section: context.l10n.t('settingsStartup'),
          title: context.l10n.t('launchAtStartup'),
          description: context.l10n.t('launchAtStartupDesc'),
          child: _buildAutoStartSettingRow(context, ref, primary),
        ),
      SettingsItem(
        id: 'keyboardShortcuts',
        category: SettingsCategory.shortcuts,
        section: context.l10n.t('shortcutGeneral'),
        title: context.l10n.t('shortcutGeneral'),
        keywords: context.l10n.t('settingsShortcutKeywords'),
        searchAliases: {
          if (settings.mainWindowBinding.isEnabled)
            settings.mainWindowBinding.label(): context.l10n.t(
              'mainWindowShortcut',
            ),
          for (final action in WindowShortcut.values)
            if (settings.windowShortcuts.bindingFor(action).isEnabled)
              settings.windowShortcuts.bindingFor(action).label(): context.l10n
                  .t(action.labelKey),
        },
        searchLabels: [
          context.l10n.t('mainWindowShortcut'),
          for (final action in WindowShortcut.values)
            context.l10n.t(action.labelKey),
        ],
        child: const KeyboardShortcutSettings(
          group: KeyboardShortcutGroup.general,
        ),
      ),
      SettingsItem(
        id: 'mirrorKeyboardShortcuts',
        category: SettingsCategory.shortcuts,
        section: context.l10n.t('shortcutMirroring'),
        title: context.l10n.t('shortcutMirroring'),
        keywords: context.l10n.t('settingsShortcutKeywords'),
        description: context.l10n.t('shortcutMirrorHint'),
        searchAliases: {
          for (final action in MirrorShortcut.values)
            if (settings.mirrorShortcuts.bindingFor(action).isEnabled)
              settings.mirrorShortcuts.bindingFor(action).label(): context.l10n
                  .t(action.labelKey),
        },
        searchLabels: [
          for (final action in MirrorShortcut.values)
            context.l10n.t(action.labelKey),
        ],
        child: const KeyboardShortcutSettings(
          group: KeyboardShortcutGroup.mirroring,
        ),
      ),
      SettingsItem(
        id: 'notifications',
        category: SettingsCategory.notifications,
        section: context.l10n.t('notificationSettingsTitle'),
        title: context.l10n.t('notificationSettingsTitle'),
        keywords: context.l10n.t('settingsNotificationKeywords'),
        searchAliases: {
          for (final label in notificationPlatforms)
            '$label ${context.l10n.t('deviceConnectNotification')}': label,
        },
        description: [
          for (final key in [
            'deviceConnectNotificationDesc',
            'notificationBodyPreviewDesc',
            'notificationPermissionDesc',
          ])
            context.l10n.t(key),
        ].join(' '),
        searchLabels: [
          for (final key in [
            'deviceConnectNotification',
            'notificationBodyPreview',
            'notificationPermission',
          ])
            context.l10n.t(key),
        ],
        standalone: true,
        child: _buildNotificationSectionCard(context, ref, primary),
      ),
      SettingsItem(
        id: 'saveDirectory',
        category: SettingsCategory.storage,
        section: context.l10n.t('settingsFiles'),
        title: context.l10n.t('saveDirectory'),
        keywords: context.l10n.t('settingsFileKeywords'),
        description: settings.screenshotSavePath.isEmpty
            ? context.l10n.t('notSetDefaultPath')
            : settings.screenshotSavePath,
        child: _buildSettingRow(
          context,
          label: context.l10n.t('saveDirectory'),
          subtitle: settings.screenshotSavePath.isEmpty
              ? context.l10n.t('notSetDefaultPath')
              : settings.screenshotSavePath,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (settings.screenshotSavePath.isNotEmpty) ...[
                _buildTextActionButton(
                  context: context,
                  text: isZh ? '打开' : 'Open',
                  onTap: () {
                    ref
                        .read(hostPlatformServiceProvider)
                        .openDirectory(settings.screenshotSavePath);
                  },
                ),
                const SizedBox(width: 16),
              ],
              _buildTextActionButton(
                context: context,
                text: isZh ? '更改' : 'Change',
                onTap: () async {
                  final path = await getDirectoryPath();
                  if (path != null) {
                    await controller.setScreenshotSavePath(path);
                  }
                },
              ),
            ],
          ),
        ),
      ),
      SettingsItem(
        id: 'cacheFolders',
        category: SettingsCategory.storage,
        section: context.l10n.t('settingsCache'),
        title: context.l10n.t('cacheFolders'),
        description: context.l10n.t('cacheFoldersDesc'),
        keywords: context.l10n.t('settingsStorageKeywords'),
        child: _buildCacheSettingRow(context, ref, primary),
      ),
      SettingsItem(
        id: 'appVersion',
        category: SettingsCategory.about,
        section: context.l10n.t('aboutAndSupport'),
        title: context.l10n.t('appVersion'),
        searchLabels: [
          context.l10n.t('checkUpdate'),
          if (settings.developerModeEnabled) context.l10n.t('developerOptions'),
        ],
        child: SettingsDeveloperEntry(
          brandGreen: primary,
          onCheckUpdate: () => showDialog<void>(
            context: context,
            builder: (_) => DashboardUpdateDialog(
              controller: ref.read(appUpdateControllerProvider),
              quit: quit,
              openUri: ref.read(hostPlatformServiceProvider).openWebUri,
            ),
          ),
        ),
      ),
      SettingsItem(
        id: 'automaticUpdates',
        category: SettingsCategory.about,
        section: context.l10n.t('aboutAndSupport'),
        title: context.l10n.t('automaticUpdates'),
        description: context.l10n.t('automaticUpdatesDesc'),
        child: _buildSettingRow(
          context,
          label: context.l10n.t('automaticUpdates'),
          subtitle: context.l10n.t('automaticUpdatesDesc'),
          child: Semantics(
            label: context.l10n.t('automaticUpdates'),
            child: CupertinoSwitch(
              key: const ValueKey('automatic-updates-switch'),
              activeTrackColor: primary,
              value: settings.automaticUpdates,
              onChanged: (enabled) async {
                try {
                  await controller.setAutomaticUpdates(enabled);
                } catch (_) {
                  if (context.mounted) {
                    AppToast.show(
                      context,
                      context.l10n.t('automaticUpdatesSaveFailed'),
                      isError: true,
                    );
                  }
                }
              },
            ).compactSwitch(),
          ),
        ),
      ),
      SettingsItem(
        id: 'feedback',
        category: SettingsCategory.about,
        section: context.l10n.t('aboutAndSupport'),
        title: context.l10n.t('settingsFeedback'),
        child: const SettingsFeedbackEntry(),
      ),
    ];
  }
}
