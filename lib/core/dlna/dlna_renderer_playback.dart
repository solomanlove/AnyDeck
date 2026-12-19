part of 'dlna_renderer_service.dart';

/// 播放器回退与媒体错误隔离；失败不关闭 DLNA 发现和控制服务。
extension DlnaRendererPlayback on DlnaRendererService {
  // 旧 libmpv 窗口可能仍在退出，不能因此禁用新片源的 AVPlayer 控件。
  bool get _openingFallback => _openingFallbackGeneration == _mediaGeneration;

  bool get _canControlPlayback =>
      _currentUrl != null &&
      _playerReset == null &&
      !_openingFallback &&
      (_transportState == 'PLAYING' || _transportState == 'PAUSED_PLAYBACK');

  /// macOS 由 AppKit 提供控件，Windows 由独立播放窗口接收同一份快照。
  Future<void> _syncPlaybackControls() async {
    try {
      final controls = {
        'generation': _mediaGeneration,
        'fallback': _fallback.isActive,
        'enabled': _canControlPlayback,
        'paused': _transportState == 'PAUSED_PLAYBACK',
        'muted': _muted,
      };
      if (_nativePlayer) {
        await DlnaRendererService._player.invokeMethod<void>(
          'setPlaybackControls',
          controls,
        );
      } else if (_fallback.hasWindow) {
        await _fallback.invoke<bool>('dlnaControls', controls);
      }
    } catch (error) {
      debugPrint('[DLNA] playback controls unavailable: $error');
    }
  }

  /// 只接受当前窗口针对当前媒体的明确动作，迟到的继续播放不能重新打开媒体。
  Future<void> _handlePlaybackAction(Object? arguments) async {
    if (arguments is! Map) return;
    try {
      await _serializeControl(() async {
        if (!_canControlPlayback ||
            arguments['generation'] != _mediaGeneration ||
            arguments['fallback'] != _fallback.isActive) {
          return null;
        }
        switch (arguments['action']) {
          case 'pause' when _transportState == 'PLAYING':
            return _execute('Pause', '');
          case 'play' when _transportState == 'PAUSED_PLAYBACK':
            return _execute('Play', '');
          case 'mute' when !_muted:
            return _setMuted(true);
          case 'unmute' when _muted:
            return _setMuted(false);
        }
        return null;
      });
    } catch (error) {
      debugPrint('[DLNA] playback action failed: $error');
    }
  }

  /// AVPlayer 报错后只对当前仍在播放的媒体执行一次 libmpv 回退。
  Future<void> _handleNativeFailure(String detail, int generation) async {
    debugPrint('[DLNA] AVPlayer failed: $detail');
    await _openFallback(detail, generation: generation, stopNative: true);
  }

  Future<void> _openFallback(
    String detail, {
    required int generation,
    required bool stopNative,
  }) async {
    if (generation != _mediaGeneration ||
        _currentUrl == null ||
        _transportState != 'PLAYING' ||
        _openingFallback ||
        _fallback.isActive) {
      return;
    }
    _openingFallbackGeneration = generation;
    unawaited(_syncPlaybackControls());
    while (true) {
      final pending = _fallbackOperation;
      if (pending == null) break;
      await pending;
    }
    final url = _currentUrl;
    if (generation != _mediaGeneration || url == null) return;
    final operation = Completer<void>();
    _fallbackOperation = operation.future;
    try {
      final volume = await _initialVolume();
      if (generation != _mediaGeneration) return;
      if (stopNative) {
        await DlnaRendererService._player.invokeMethod<void>(
          'prepare',
          _loadingText,
        );
        if (generation != _mediaGeneration) return;
      }
      final muted = _muted;
      debugPrint('[DLNA] starting libmpv fallback');
      final opened = await _fallback.open(
        url,
        title: _serverName,
        loadingText: _loadingText,
        volume: volume,
        muted: muted,
        alwaysOnTop: _alwaysOnTop,
      );
      if (_mediaGeneration != generation) {
        await _fallback.stop();
        return;
      }
      if (!opened) {
        _transportState = 'STOPPED';
        _playbackError = '$detail; libmpv could not render a video frame';
      } else {
        // 首帧等待期间手机仍可暂停或静音，窗口打开后补齐最新状态。
        if (muted != _muted) {
          await _fallback.invoke<bool>('dlnaSetMute', _muted);
        }
        if (_mediaGeneration != generation) return;
        if (_transportState == 'PAUSED_PLAYBACK') {
          await _fallback.invoke<bool>('dlnaPause');
        }
        if (_mediaGeneration != generation) return;
        if (_nativePlayer) {
          await DlnaRendererService._player.invokeMethod<void>('stop');
        } else if (volume != _volume) {
          await _fallback.invoke<bool>('dlnaSetVolume', _volume);
        }
        _playbackError = null;
        debugPrint('[DLNA] libmpv fallback playing');
      }
    } catch (error) {
      if (_mediaGeneration != generation) return;
      _playbackError = detail;
      _transportState = 'STOPPED';
      debugPrint('[DLNA] libmpv fallback exception: $error');
    } finally {
      if (_openingFallbackGeneration == generation) {
        _openingFallbackGeneration = null;
      }
      _fallbackOperation = null;
      operation.complete();
      _notifyControlChange();
      unawaited(_notifySubscribers());
    }
  }
}
