import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/scrcpy/screen_record_provider.dart';
import '../../l10n/app_localizations.dart';
import '../../widget/app_toast.dart';

/// 在当前设备的可见控件中监听后台结束事件，按实际保存结果提示一次。
void listenScreenRecordingResult(
  BuildContext context,
  WidgetRef ref,
  String deviceId,
) {
  ref.listen(
    screenRecordProvider(deviceId)
        .select((state) => (state.error, state.autoSavedPath)),
    (_, result) {
      if (!context.mounted) return;
      final (error, path) = result;
      if (error != null) {
        AppToast.show(
          context,
          context.l10n.t('recordFailed').replaceAll('{error}', error),
          isError: true,
        );
      } else if (path != null) {
        AppToast.show(
          context,
          context.l10n.t('recordSuccess').replaceAll('{path}', path),
        );
      }
    },
  );
}

/// 设备菜单、控制页和投屏工具栏共用启停入口，文件保存由设备会话负责。
Future<void> toggleDeviceScreenRecording(
  BuildContext context,
  WidgetRef ref,
  String deviceId, {
  int? displayId,
}) async {
  final state = ref.read(screenRecordProvider(deviceId));
  if (state.isBusy) return;
  final notifier = ref.read(screenRecordProvider(deviceId).notifier);
  try {
    if (state.isRecording) {
      final path = await notifier.stop();
      if (context.mounted && path != null) {
        AppToast.show(
          context,
          context.l10n.t('recordSuccess').replaceAll('{path}', path),
        );
      }
    } else {
      await notifier.start(displayId: displayId);
    }
  } catch (error) {
    if (context.mounted) {
      AppToast.show(
        context,
        context.l10n.t('recordFailed').replaceAll('{error}', '$error'),
        isError: true,
      );
    }
  }
}
