import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/modules/saved_recordings_provider.dart';

/// 窗口接收原生自行完成的录屏。路径随成功回调送达，无需轮询保存目录。
final nativeRecordingEventsProvider = Provider.autoDispose<void>((ref) {
  const channel = MethodChannel('anydeck/recording_saved');
  channel.setMethodCallHandler((call) async {
    final path = call.arguments;
    if (call.method == 'saved' && path is String) {
      ref.read(savedRecordingsProvider.notifier).add(path);
    }
  });
  ref.onDispose(() => channel.setMethodCallHandler(null));
});
