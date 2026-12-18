import 'dart:async';
import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:window_manager/window_manager.dart';

import '../../l10n/app_localizations.dart';
import '../multi_window_compat.dart';
import '../../settings/app_settings_controller.dart';
import '../../theme/app_theme.dart';
import '../desktop_window_title_service.dart';
import '../sub_window_method_dispatcher.dart';
import '../window_close_shortcut.dart';
import 'controller/dlna_window_pin_bridge.dart';

/// DLNA 的 libmpv 回退窗口；主窗口仍负责 UPnP 协议和播放状态。
///
/// [windowId] 用于把关闭和失败事件关联到当前子窗口。仅由多窗口入口创建，
/// 媒体 URL 通过 `dlnaOpen` 通道传入，不能放在窗口启动参数中。
class DlnaPlayerWindowApp extends ConsumerStatefulWidget {
  const DlnaPlayerWindowApp({super.key, required this.windowId});

  final String windowId;

  @override
  ConsumerState<DlnaPlayerWindowApp> createState() => _DlnaPlayerWindowAppState();
}

class _DlnaPlayerWindowAppState extends ConsumerState<DlnaPlayerWindowApp>
    with WindowListener {
  WindowMethodChannel _events = const WindowMethodChannel(
    'any_deck/dlna_fallback_events',
    mode: ChannelMode.unidirectional,
  );
  final _pinBridge = DlnaWindowPinBridge();
  late final Player _player;
  late final VideoController _video;
  StreamSubscription<String>? _errorSubscription;
  Timer? _startupTimer;
  bool _closing = false;
  bool _opening = false;
  bool _loading = true;
  bool _renderedFrame = false;
  bool _muted = false;
  bool _isAlwaysOnTop = false;
  bool _pinBusy = false;
  int? _generation;
  bool _paused = false;
  double _volume = 1;
  String _loadingText = '';
  String _pinLabel = '';
  String _unpinLabel = '';
  String? _lastError;

  @override
  void initState() {
    super.initState();
    ref.listenManual(
      appSettingsProvider.select((settings) => settings.themeMode),
      (_, mode) => unawaited(DesktopWindowTitleService.setAppearance(mode)),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(DesktopWindowTitleService.setAppearance(
          ref.read(appSettingsProvider).themeMode,
        ));
      }
    });
    _player = Player();
    _video = VideoController(_player);
    _errorSubscription = _player.stream.error.listen((error) {
      _lastError = _safeError(error);
      debugPrint('[DLNA] libmpv error: $_lastError');
      if (!_opening && !_closing) {
        unawaited(_notify('failed', _lastError).then((_) => _close(notify: false)));
      }
    });
    windowManager.addListener(this);
    unawaited(windowManager.setPreventClose(true));
    _pinBridge.listen(_toggleAlwaysOnTop);
    SubWindowMethodDispatcher.registerHandler(_handleCall);
    // 超时后才进入 Dart 的隐藏窗口可能错过 dlnaStop，未收到媒体时自行退出。
    _startupTimer = Timer(const Duration(seconds: 15), () {
      unawaited(_close(notify: false));
    });
  }

  /// 不记录媒体地址、签名参数或播放器返回的完整 URL。
  String _safeError(String message) => message.replaceAll(
    RegExp(r'https?://[^\s"\x27<>]+', caseSensitive: false),
    '[media URL]',
  );

  Future<void> _notify(String method, [String? detail]) async {
    try {
      await _events.invokeMethod<void>(method, {
        'windowId': widget.windowId,
        'detail': ?detail,
      });
    } catch (error) {
      debugPrint('[DLNA] fallback notification failed: $error');
    }
  }

  Future<dynamic> _handleCall(MethodCall call) async {
    if (_closing) return null;
    switch (call.method) {
      case 'dlnaControls':
        final controls = call.arguments;
        if (controls is! Map || !mounted) return false;
        setState(() {
          _generation = controls['enabled'] == true
              ? controls['generation'] as int?
              : null;
          _paused = controls['paused'] == true;
          _muted = controls['muted'] == true;
        });
        return true;
      case 'dlnaOpen':
        _startupTimer?.cancel();
        final args = call.arguments;
        if (args is! Map) return false;
        if (args['airplay'] == true) {
          _events = const WindowMethodChannel(
            'any_deck/airplay_video_events',
            mode: ChannelMode.unidirectional,
          );
        }
        final raw = args['url'];
        final uri = raw is String ? Uri.tryParse(raw) : null;
        if (uri == null ||
            !['http', 'https'].contains(uri.scheme) ||
            uri.host.isEmpty) {
          return false;
        }
        _opening = true;
        _lastError = null;
        _pinLabel = args['pinLabel'] as String? ?? _pinLabel;
        _unpinLabel = args['unpinLabel'] as String? ?? _unpinLabel;
        await _setAlwaysOnTop(args['alwaysOnTop'] == true);
        if (mounted) {
          setState(() {
            _loading = true;
            _loadingText = args['loadingText'] as String? ?? '';
          });
        }
        try {
          final title = args['title'];
          if (title is String && title.isNotEmpty) {
            await windowManager.setTitle(title);
          }
          _volume = ((args['volume'] as num?)?.toDouble() ?? 1).clamp(0, 1);
          _muted = args['muted'] == true;
          await _player.setVolume(_muted ? 0 : _volume * 100);
          await _player.open(Media(raw));
          // media_kit_video 的首帧 Future 只完成一次；复用窗口时改等新媒体进度。
          if (_renderedFrame) {
            if (_player.state.position <= Duration.zero) {
              await _player.stream.position
                  .firstWhere((position) => position > Duration.zero)
                  .timeout(const Duration(seconds: 18));
            }
          } else {
            await _video.waitUntilFirstFrameRendered.timeout(
              const Duration(seconds: 18),
            );
          }
          if (_lastError != null || _closing) return false;
          await showCurrentAdbManageSubWindow();
          _renderedFrame = true;
          if (mounted) setState(() => _loading = false);
          debugPrint('[DLNA] libmpv first frame rendered');
          return true;
        } catch (error) {
          debugPrint('[DLNA] libmpv open failed: ${_safeError('$error')}');
          return false;
        } finally {
          _opening = false;
        }
      case 'dlnaPrepare':
        _opening = true;
        if (mounted) setState(() => _loading = true);
        try {
          await _player.stop();
        } finally {
          _opening = false;
        }
        return true;
      case 'dlnaSetLoadingText':
        final text = call.arguments;
        if (text is! String) return false;
        if (mounted) setState(() => _loadingText = text);
        return true;
      case 'dlnaSetPinLabels':
        final labels = call.arguments;
        if (labels is! Map ||
            labels['pin'] is! String ||
            labels['unpin'] is! String) {
          return false;
        }
        if (mounted) {
          setState(() {
            _pinLabel = labels['pin'] as String;
            _unpinLabel = labels['unpin'] as String;
          });
        }
        await _syncPinButton();
        return true;
      case 'airplayShow':
        await showCurrentAdbManageSubWindow();
        return true;
      case 'airplayRate':
        final rate = (call.arguments as num).toDouble();
        if (!rate.isFinite || rate < 0 || rate > 4) return false;
        if (rate == 0) {
          await _player.pause();
        } else {
          await _player.setRate(rate);
          await _player.play();
        }
        return true;
      case 'airplayState':
        final state = _player.state;
        return {
          'state': state.completed ? 2 : (state.buffering ? 0 : 1),
          'position': state.position.inMilliseconds / 1000,
          'duration': state.duration.inMilliseconds / 1000,
          'rate': state.playing ? state.rate : 0,
        };
      case 'dlnaPlay':
        await _player.play();
        return true;
      case 'dlnaPause':
        await _player.pause();
        return true;
      case 'dlnaSeek':
        final seconds = (call.arguments as num?)?.toDouble();
        if (seconds == null || !seconds.isFinite || seconds < 0) return false;
        await _player.seek(Duration(milliseconds: (seconds * 1000).round()));
        return true;
      case 'dlnaPosition':
        return _player.state.position.inMilliseconds / 1000;
      case 'dlnaDuration':
        return _player.state.duration.inMilliseconds / 1000;
      case 'dlnaSetVolume':
        final volume = (call.arguments as num?)?.toDouble();
        if (volume == null || !volume.isFinite) return false;
        _volume = volume.clamp(0, 1);
        await _player.setVolume(_muted ? 0 : _volume * 100);
        return true;
      case 'dlnaGetVolume':
        return _volume;
      case 'dlnaSetMute':
        if (call.arguments is! bool) return false;
        _muted = call.arguments == true;
        await _player.setVolume(_muted ? 0 : _volume * 100);
        return true;
      case 'dlnaGetMute':
        return _muted;
      case 'dlnaSetTitle':
        final title = call.arguments;
        if (title is! String || title.isEmpty) return false;
        await windowManager.setTitle(title);
        return true;
      case 'dlnaStop':
        await _close(notify: false);
        return true;
    }
    return null;
  }

  /// 优先使用当前子窗口的原生通道，避免误改主窗口的层级。
  Future<bool> _setAlwaysOnTop(bool value) async {
    try {
      await _pinBridge.setAlwaysOnTop(value);
    } on MissingPluginException {
      try {
        await windowManager.setAlwaysOnTop(value);
      } catch (error) {
        debugPrint('[DLNA] fallback pin failed: $error');
        return false;
      }
    } catch (error) {
      debugPrint('[DLNA] fallback pin failed: $error');
      return false;
    }
    if (mounted) setState(() => _isAlwaysOnTop = value);
    await _syncPinButton();
    return true;
  }

  Future<void> _syncPinButton() async {
    if (Platform.isWindows) return;
    try {
      await _pinBridge.update(
        pinned: _isAlwaysOnTop,
        pinLabel: _pinLabel,
        unpinLabel: _unpinLabel,
      );
    } catch (error) {
      debugPrint('[DLNA] titlebar pin update failed: $error');
    }
  }

  Future<void> _toggleAlwaysOnTop() async {
    if (_pinBusy) return;
    setState(() => _pinBusy = true);
    try {
      final value = !_isAlwaysOnTop;
      if (!await _setAlwaysOnTop(value)) return;
      await _events.invokeMethod<void>('pinChanged', {
        'windowId': widget.windowId,
        'pinned': value,
      });
    } catch (error) {
      debugPrint('[DLNA] fallback pin notification failed: $error');
    } finally {
      if (mounted) setState(() => _pinBusy = false);
    }
  }

  Future<void> _close({required bool notify}) async {
    if (_closing) return;
    _closing = true;
    try {
      if (notify) await _notify('stopped');
      await _player.stop();
    } finally {
      await windowManager.setPreventClose(false);
      // macOS 的 destroy 会调用 NSApp.terminate；这里只关闭当前播放子窗口。
      await windowManager.close();
    }
  }

  @override
  void onWindowClose() => unawaited(_close(notify: true));

  @override
  void dispose() {
    _startupTimer?.cancel();
    _pinBridge.dispose();
    SubWindowMethodDispatcher.removeHandler(_handleCall);
    windowManager.removeListener(this);
    unawaited(_errorSubscription?.cancel());
    unawaited(_player.dispose());
    super.dispose();
  }

  // 与 SOAP 命令共用主窗口的串行队列，避免按钮和手机操作互相覆盖。
  Future<void> _action(String action) async {
    if (_generation == null || _closing) return;
    try {
      await _events.invokeMethod<void>('playbackAction', {
        'windowId': widget.windowId,
        'fallback': true,
        'generation': _generation,
        'action': action,
      });
    } catch (error) {
      debugPrint('[DLNA] action failed: $error');
    }
  }

  Widget _windowsControls() {
    final language = ref.watch(appSettingsProvider.select((s) => s.language));
    final text = AppLocalizations(language.locale).t;
    void play() => unawaited(_action(_paused ? 'play' : 'pause'));
    void mute() => unawaited(_action(_muted ? 'unmute' : 'mute'));
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): play,
        const SingleActivator(LogicalKeyboardKey.keyM): mute,
      },
      child: Focus(
        autofocus: true,
        child: Align(
          alignment: Alignment.topRight,
          child: Material(
            color: Colors.black54,
            borderRadius: BorderRadius.circular(8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: text(_paused ? 'dlnaResume' : 'dlnaPause'),
                  onPressed: _generation == null ? null : play,
                  icon: Icon(_paused ? Icons.play_arrow : Icons.pause),
                  color: Colors.white,
                ),
                IconButton(
                  tooltip: text(_muted ? 'dlnaUnmute' : 'dlnaMute'),
                  onPressed: _generation == null ? null : mute,
                  icon: Icon(_muted ? Icons.volume_off : Icons.volume_up),
                  color: Colors.white,
                ),
                IconButton(
                  tooltip: _isAlwaysOnTop ? _unpinLabel : _pinLabel,
                  onPressed: _pinBusy ? null : _toggleAlwaysOnTop,
                  icon: Icon(_isAlwaysOnTop ? Icons.push_pin : Icons.push_pin_outlined),
                  color: Colors.white,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildAppTheme(
      Brightness.light,
      themeColor: ref.watch(appSettingsProvider.select((settings) => settings.themeColor)),
    ),
    darkTheme: buildAppTheme(
      Brightness.dark,
      themeColor: ref.watch(appSettingsProvider.select((settings) => settings.themeColor)),
    ),
    themeMode: ref.watch(appSettingsProvider.select((settings) => settings.themeMode)),
    home: WindowCloseShortcut(
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            Video(
              controller: _video,
              fit: BoxFit.contain,
              fill: Colors.black,
              controls: (_) => const SizedBox.shrink(),
            ),
            if (Platform.isWindows && !_loading) _windowsControls(),
            if (_loading)
              ColoredBox(
                color: Colors.black,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(color: Colors.white),
                      if (_loadingText.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Text(
                          _loadingText,
                          style: const TextStyle(color: Colors.white),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
