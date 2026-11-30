import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

import '../../widget/app_dropdown.dart';
import '../../settings/app_settings_controller.dart';
import '../../l10n/app_localizations.dart';
import '../../theme/app_theme.dart';
import '../../widget/app_toast.dart';
import '../../../core/scrcpy/embedded_scrcpy_service.dart';
import '../../../core/scrcpy/scrcpy_launch_options.dart';
import '../../../core/providers/app_providers.dart';

const _knownMirrorBitrates = {2000000, 4000000, 8000000, 16000000, 32000000};
const _knownMirrorMaxSizes = {0, 720, 1080, 1440, 1920};

/// 启动外部原生投屏
Future<void> launchExternalMirror({
  required BuildContext context,
  required WidgetRef ref,
  required String deviceId,
  required String windowId,
  required bool isAlwaysOnTop,
}) async {
  // 1. 获取当前设置
  final settings = ref.read(appSettingsProvider);
  final bitrateMbps = (settings.mirrorVideoBitrate / 1000000).round();
  final options = ScrcpyLaunchOptions(
    maxSize: settings.mirrorMaxSize == 0 ? 1920 : settings.mirrorMaxSize,
    videoBitRate: '${bitrateMbps}M',
    alwaysOnTop: isAlwaysOnTop,
    noAudio: !settings.mirrorAudioEnabled,
  );

  // 2. 停止内嵌投屏
  await ref.read(activeEmbeddedMirrorProvider(deviceId).notifier).forceStop();

  // 3. 启动外部投屏
  try {
    final session = await ref
        .read(scrcpyServiceProvider)
        .start(deviceId: deviceId, options: options);
    ref.read(scrcpySessionsProvider.notifier).add(session);

    if (context.mounted) {
      AppToast.show(
        context,
        context.l10n.t('externalMirrorStarted'),
        type: AppToastType.info,
      );
    }

    // 4. 关闭当前独立投屏窗口
    await windowManager.close();
  } catch (e) {
    if (context.mounted) {
      AppToast.show(
        context,
        context.l10n
            .t('startExternalMirrorFailed')
            .replaceAll('{error}', e.toString()),
        isError: true,
      );
    }
  }
}

/// 显示投屏设置对话框
void showMirrorSettingsDialog({
  required BuildContext context,
  required WidgetRef ref,
  required String deviceId,
  required String windowId,
  required bool isAlwaysOnTop,
}) {
  final settings = ref.read(appSettingsProvider);
  int selectedBitrate = settings.mirrorVideoBitrate;
  int selectedMaxSize = settings.mirrorMaxSize;

  final sdkVersion = ref.read(deviceSdkVersionProvider(deviceId)) ?? 0;
  final isAudioSupported = sdkVersion == 0 || sdkVersion >= 30;
  bool selectedAudio = isAudioSupported ? settings.mirrorAudioEnabled : false;

  showDialog<void>(
    context: context,
    useRootNavigator: true,
    builder: (BuildContext context) {
      return StatefulBuilder(
        builder: (context, setDialogState) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final cardColor = isDark
              ? const Color(0xff1e1e1e)
              : const Color(0xffffffff);
          final titleStyle = Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
            fontSize: 13,
          );
          final dropdownStyle = Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(fontSize: 13);

          return AlertDialog(
            backgroundColor: cardColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            titlePadding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            title: Row(
              children: [
                Icon(
                  Icons.settings,
                  color: Theme.of(context).appColors.toolbarForeground,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Text(
                  context.l10n.t('mirrorQualitySettings'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.l10n.t('videoBitrateLabel'), style: titleStyle),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5),
                      ),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: AppDropdownButton<int>(
                        value: selectedBitrate,
                        isExpanded: true,
                        dropdownColor: cardColor,
                        borderRadius: BorderRadius.circular(12),
                        icon: const Icon(CupertinoIcons.chevron_down, size: 16),
                        style: dropdownStyle,
                        items: [
                          DropdownMenuItem(
                            value: 2000000,
                            child: Text(context.l10n.t('bitrate2Mbps')),
                          ),
                          DropdownMenuItem(
                            value: 4000000,
                            child: Text(context.l10n.t('bitrate4Mbps')),
                          ),
                          DropdownMenuItem(
                            value: 8000000,
                            child: Text(context.l10n.t('bitrate8Mbps')),
                          ),
                          DropdownMenuItem(
                            value: 16000000,
                            child: Text(context.l10n.t('bitrate16Mbps')),
                          ),
                          DropdownMenuItem(
                            value: 32000000,
                            child: Text(context.l10n.t('bitrate32Mbps')),
                          ),
                          // 保留旧版本或外部设置写入的值，避免下拉框因缺少当前值而断言。
                          if (!_knownMirrorBitrates.contains(selectedBitrate))
                            DropdownMenuItem(
                              value: selectedBitrate,
                              child: Text('${selectedBitrate / 1000000} Mbps'),
                            ),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setDialogState(() => selectedBitrate = val);
                          }
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(context.l10n.t('maxSizeLabel'), style: titleStyle),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5),
                      ),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: AppDropdownButton<int>(
                        value: selectedMaxSize,
                        isExpanded: true,
                        dropdownColor: cardColor,
                        borderRadius: BorderRadius.circular(12),
                        icon: const Icon(CupertinoIcons.chevron_down, size: 16),
                        style: dropdownStyle,
                        items: [
                          DropdownMenuItem(
                            value: 0,
                            child: Text(context.l10n.t('sizeOriginal')),
                          ),
                          DropdownMenuItem(
                            value: 720,
                            child: const Text('720p (1280x720)'),
                          ),
                          DropdownMenuItem(
                            value: 1080,
                            child: const Text('1080p (1920x1080, 默认)'),
                          ),
                          DropdownMenuItem(
                            value: 1440,
                            child: const Text('1440p (2K / 2560x1440)'),
                          ),
                          const DropdownMenuItem(
                            value: 1920,
                            child: Text('1920 px'),
                          ),
                          // 自定义尺寸也要有唯一选项，打开设置时保持原值。
                          if (!_knownMirrorMaxSizes.contains(selectedMaxSize))
                            DropdownMenuItem(
                              value: selectedMaxSize,
                              child: Text('$selectedMaxSize px'),
                            ),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setDialogState(() => selectedMaxSize = val);
                          }
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          context.l10n.t('audioForwardingLabel'),
                          style: titleStyle,
                        ),
                      ),
                      Switch(
                        value: selectedAudio,
                        activeTrackColor: Theme.of(context).colorScheme.primary,
                        onChanged: isAudioSupported
                            ? (val) {
                                setDialogState(() => selectedAudio = val);
                              }
                            : null,
                      ),
                    ],
                  ),
                  if (!isAudioSupported) ...[
                    const SizedBox(height: 4),
                    Text(
                      context.l10n.t('audioForwardingNotSupported'),
                      style: const TextStyle(
                        color: Colors.orangeAccent,
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                  // const SizedBox(height: 6),
                  // const Text(
                  //   '注意：当前内嵌投屏窗口因底层限制无法直接播放音频。如需使用音频转发到电脑播放，请使用外部原生投屏。',
                  //   style: TextStyle(
                  //     color: Colors.orangeAccent,
                  //     fontSize: 11,
                  //     fontWeight: FontWeight.w500,
                  //   ),
                  // ),
                  // const SizedBox(height: 12),
                  // OutlinedButton.icon(
                  //   style: OutlinedButton.styleFrom(
                  //     side: const BorderSide(color: Color(0xff2ec46b)),
                  //     foregroundColor: const Color(0xff2ec46b),
                  //     padding: const EdgeInsets.symmetric(
                  //       vertical: 8,
                  //       horizontal: 12,
                  //     ),
                  //     shape: RoundedRectangleBorder(
                  //       borderRadius: BorderRadius.circular(8),
                  //     ),
                  //   ),
                  //   icon: const Icon(Icons.open_in_new, size: 14),
                  //   label: const Text(
                  //     '启动外部原生投屏 (支持音频播放)',
                  //     style: TextStyle(fontSize: 12),
                  //   ),
                  //   onPressed: () {
                  //     Navigator.of(context).pop();
                  //     launchExternalMirror(
                  //       context: context,
                  //       ref: ref,
                  //       deviceId: deviceId,
                  //       windowId: windowId,
                  //       isAlwaysOnTop: isAlwaysOnTop,
                  //     );
                  //   },
                  // ),
                  const SizedBox(height: 12),
                  Text(
                    context.l10n.t('mirrorSettingsNote'),
                    style: const TextStyle(color: Colors.grey, fontSize: 11),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(
                  context.l10n.t('cancel'),
                  style: const TextStyle(color: Colors.grey, fontSize: 13),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  foregroundColor: Colors.white,
                ),
                onPressed: () async {
                  Navigator.of(context).pop();

                  // 保存配置
                  await ref
                      .read(appSettingsProvider.notifier)
                      .setMirrorVideoBitrate(selectedBitrate);
                  await ref
                      .read(appSettingsProvider.notifier)
                      .setMirrorMaxSize(selectedMaxSize);
                  await ref
                      .read(appSettingsProvider.notifier)
                      .setMirrorAudioEnabled(selectedAudio);

                  // 提示并重启
                  if (context.mounted) {
                    AppToast.show(
                      context,
                      context.l10n.t('reloadingMirrorSettings'),
                      type: AppToastType.info,
                    );
                  }

                  // 自动重连投屏
                  await ref
                      .read(activeEmbeddedMirrorProvider(deviceId).notifier)
                      .restartMirroring();
                },
                child: Text(
                  context.l10n.t('saveAndApply'),
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ],
          );
        },
      );
    },
  );
}
