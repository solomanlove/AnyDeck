import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../core/adb/wireless/adb_mdns_discovery.dart';
import '../../../core/providers/modules/adb_reconnect_provider.dart';
import '../../../core/providers/modules/device_tracking_providers.dart';
import '../../../core/providers/modules/service_providers.dart';

/// 展开诊断行时读取当前快照，不启动新监听或后台诊断轮询。
String adbRuntimeStats(WidgetRef ref, AppLocalizations l10n) {
  final tracker = ref.read(deviceDiscoveryTrackerProvider.exists)
      ? ref.read(deviceDiscoveryTrackerProvider)
      : null;
  final auto = ref.read(adbReconnectProvider.exists)
      ? ref.read(adbReconnectProvider.notifier)
      : null;
  final mdns = AdbMdnsDiscovery(ref.read(adbServiceProvider));
  final values = {
    'status': l10n.t(tracker?.tracking == true ? 'adbListening' : 'adbWaiting'),
    'frames': tracker?.frames ?? 0,
    'restarts': tracker?.restarts ?? 0,
    'wait': tracker?.retrySeconds ?? 0,
    'error': tracker?.lastError ?? '—',
    'queries': mdns.queries,
    'errors': mdns.failures,
    'tls': mdns.tls,
    'tcp': mdns.tcp,
    'success': auto?.successes ?? 0,
    'attempts': auto?.attempts ?? 0,
    'pending': auto?.pending ?? 0,
    'network': auto?.networkEvents ?? 0,
  };
  return l10n
      .t('adbStats')
      .replaceAllMapped(RegExp(r'\{(\w+)\}'), (m) => values[m[1]].toString());
}
