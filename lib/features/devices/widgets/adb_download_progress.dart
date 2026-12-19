import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../core/adb/adb_environment_service.dart';
import '../../../core/adb/platform_tools_package.dart';
import '../../harmony_share/widgets/harmony_share_format.dart'
    show formatShareBytes;

/// 三个安装入口复用进度说明，测速、校验、解压期间不展示过期的速度。
String adbDownloadLabel(BuildContext context, AdbEnvironmentInfo info) {
  final t = context.l10n.t;
  if (info.status == AdbEnvironmentStatus.extracting) return t('adbExtracting');
  final transfer = info.transfer;
  if (transfer == null) return t('adbProbing');
  final source = t(switch (transfer.source) {
    PlatformToolsSource.googleChina => 'adbSourceChina',
    PlatformToolsSource.tencent => 'adbSourceTencent',
    PlatformToolsSource.googleGlobal => 'adbSourceGlobal',
  });
  if (transfer.verifying) {
    return t('adbVerifying').replaceAll('{source}', source);
  }
  return t('adbDownloading')
      .replaceAll('{progress}', '${(info.downloadProgress * 100).floor()}')
      .replaceAll('{source}', source)
      .replaceAll('{speed}', formatShareBytes(transfer.bytesPerSecond));
}

/// ADB 下载进度面板，供安装弹窗和平台引导在下载或解压时嵌入。
/// 传入 adbEnvironmentProvider 的当前快照 [info]，例如 AdbDownloadProgress(info: env)。
class AdbDownloadProgress extends StatelessWidget {
  const AdbDownloadProgress({super.key, required this.info});

  final AdbEnvironmentInfo info;

  @override
  Widget build(BuildContext context) {
    final active = info.transfer != null && !info.transfer!.verifying;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          adbDownloadLabel(context, info),
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 10),
        LinearProgressIndicator(
          value: active ? info.downloadProgress : null,
          borderRadius: BorderRadius.circular(4),
        ),
      ],
    );
  }
}
