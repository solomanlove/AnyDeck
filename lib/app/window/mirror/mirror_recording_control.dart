import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import 'mirror_toolbar_button.dart';

/// 投屏侧栏录屏按钮与时长。传入录制状态 [recording]、开始提示 [startTooltip]
/// 和启停回调 [onPressed]（为空时禁用），[buttonKey] 定位按钮，[isLoading] 显示忙态。
/// Android 传入会话秒数 [durationSeconds]，iOS 省略时从进入录制态开始计时。
class MirrorRecordingControl extends StatelessWidget {
  const MirrorRecordingControl({
    super.key,
    required this.recording,
    required this.startTooltip,
    required this.onPressed,
    this.buttonKey,
    this.durationSeconds,
    this.isLoading = false,
    this.idleColor,
  });

  final bool recording;
  final String startTooltip;
  final VoidCallback? onPressed;
  final Key? buttonKey;
  final int? durationSeconds;
  final bool isLoading;
  /// 未录制时的图标颜色，省略时跟随按钮主题。
  final Color? idleColor;

  @override
  Widget build(BuildContext context) {
    final seconds = durationSeconds;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        MirrorToolbarButton(
          key: buttonKey,
          shortcut: MirrorShortcut.recording,
          icon: MirrorToolIcon(
            recording ? MirrorToolIcons.square : MirrorToolIcons.video,
            color: recording ? Colors.red : idleColor,
          ),
          tooltip: recording ? context.l10n.t('stopRecord') : startTooltip,
          isLoading: isLoading,
          badge: recording ? const MirrorPulsingRecordBadge() : null,
          onPressed: onPressed,
        ),
        if (recording)
          seconds == null ? const _LocalTimer() : _durationLabel(seconds),
      ],
    );
  }
}

/// iOS 采集端只通知启停，按秒局部刷新，录制结束或工具栏移除时释放。
class _LocalTimer extends StatefulWidget {
  const _LocalTimer();

  @override
  State<_LocalTimer> createState() => _LocalTimerState();
}

class _LocalTimerState extends State<_LocalTimer> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _durationLabel(_timer.tick);
}

/// 统一使用累计分钟和两位秒数。
Widget _durationLabel(int seconds) {
  final m = (seconds ~/ 60).toString().padLeft(2, '0');
  final s = (seconds % 60).toString().padLeft(2, '0');
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Text(
      '$m:$s',
      style: const TextStyle(
        color: Colors.red,
        fontSize: 10,
        fontWeight: FontWeight.bold,
      ),
    ),
  );
}
