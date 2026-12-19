import '../dlna/dlna_fallback_player.dart';

/// Windows 将 AirPlay HTTP 视频放入独立的 libmpv 子窗口。
/// 事件通道、窗口状态和媒体代次均与 DLNA 分开。
class WindowsAirplayPlayer {
  WindowsAirplayPlayer({DlnaFallbackPlayer? player}) {
    _player =
        player ??
        DlnaFallbackPlayer(
          airplay: true,
          onStopped: () => _ended = true,
          onFailed: (_) => _ended = true,
          onPinChanged: (value) => _pinned = value,
          onAction: _action,
        );
  }

  late final DlnaFallbackPlayer _player;
  String _title = 'AirPlay';
  String _loading = '';
  bool _muted = false;
  bool _pinned = false;
  bool _paused = false;
  bool _ended = false;
  int _generation = -1;

  Future<void> _controls() async {
    if (!_player.isActive) return;
    await _player.invoke<bool>('dlnaControls', {
      'generation': _generation,
      'enabled': true,
      'paused': _paused,
      'muted': _muted,
    });
  }

  Future<void> _action(Object? data) async {
    if (data is! Map || data['generation'] != _generation) return;
    switch (data['action']) {
      case 'play':
        await invoke('setRate', 1.0);
      case 'pause':
        await invoke('setRate', 0.0);
      case 'mute':
        await invoke('setMute', true);
      case 'unmute':
        await invoke('setMute', false);
    }
  }

  /// 与主窗口的媒体命令保持一致。失败只结束该视频。
  Future<void> invoke(String method, [Object? value]) async {
    switch (method) {
      case 'playUrl':
        final args = value as Map;
        _generation = args['generation'] as int;
        _ended = false;
        final opened = await _player.open(
          args['url'] as String,
          title: _title,
          loadingText: _loading,
          volume: 1,
          muted: _muted,
          alwaysOnTop: _pinned,
        );
        if (!opened) throw StateError('AirPlay video unavailable');
        if ((args['position'] as num) > 0) {
          await invoke('seek', args['position']);
        }
        await invoke('setRate', args['rate']);
      case 'setTitle':
        _title = value as String;
        await _player.setTitle(_title);
      case 'setPinLabels':
        final args = value as Map;
        await _player.setPinLabels(
          args['pin'] as String,
          args['unpin'] as String,
        );
      case 'setLoadingText':
        _loading = value as String;
        if (_player.hasWindow) {
          await _player.invoke<bool>('dlnaSetLoadingText', _loading);
        }
      case 'show':
        await _player.invoke<bool>('airplayShow');
      case 'seek':
        await _player.invoke<bool>('dlnaSeek', value);
      case 'setRate':
        _paused = value == 0;
        await _player.invoke<bool>('airplayRate', value);
        await _controls();
      case 'setMute':
        _muted = value as bool;
        await _player.invoke<bool>('dlnaSetMute', value);
        await _controls();
      case 'close':
        _ended = true;
        _pinned = false;
        await _player.stop();
    }
  }

  Future<Map<dynamic, dynamic>> playbackState() async {
    final state = !_ended && _player.isActive
        ? await _player.invoke<Map>('airplayState')
        : null;
    if (state?['state'] == 2) await invoke('close');
    return {'generation': _generation, 'state': 2, ...?state};
  }
}
