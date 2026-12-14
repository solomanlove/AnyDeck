import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/scrcpy/screen_record_provider.dart';
import '../../l10n/app_localizations.dart';
import '../../widget/app_toast.dart';

/// 在当前设备的可见控件中反馈后台录制错误。保存成功由窗口顶部统一展示。
void listenScreenRecordingResult(
  BuildContext context,
  WidgetRef ref,
  String deviceId,
) {
  ref.listen(
    screenRecordProvider(deviceId).select((state) => state.error),
    (_, error) {
      if (context.mounted && error != null) {
        AppToast.show(
          context,
          context.l10n.t('recordFailed').replaceAll('{error}', error),
          isError: true,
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
      await notifier.stop();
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
