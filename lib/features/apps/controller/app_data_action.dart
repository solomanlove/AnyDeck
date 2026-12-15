import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../core/apps/adb_package.dart';
import '../../../core/apps/app_data_backup_service.dart';
import '../widgets/app_data_progress_dialog.dart';

/// 主窗口和投屏窗口共用文件选择及任务入口，取消选择时不打开进度框或调用 ADB。
Future<void> runAppDataAction(
  BuildContext context, {
  required AppDataBackupService service,
  required String deviceId,
  required AdbPackage package,
  required bool restore,
}) async {
  final path = restore
      ? (await openFile(
          acceptedTypeGroups: [
            XTypeGroup(
              label: context.l10n.t('appDataBackupFile'),
              extensions: const ['ab', 'tar'],
            ),
          ],
        ))?.path
      : await getDirectoryPath();
  if (path == null || !context.mounted) return;

  await showAppDataProgressDialog(
    context,
    appName: package.displayName,
    restore: restore,
    run: (onProgress) => restore
        ? service.restoreData(
            deviceId,
            package.name,
            path,
            onProgress: onProgress,
          )
        : service.backupData(
            deviceId,
            package.name,
            path,
            displayName: package.displayName,
            versionName: package.versionName,
            onProgress: onProgress,
          ),
  );
}
