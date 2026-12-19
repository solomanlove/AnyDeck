// 隔离 libmpv 窗口，核对视频命令和手机端看到的播放状态。
import 'package:any_deck/core/airplay/windows_airplay_player.dart';
import 'package:any_deck/core/dlna/dlna_fallback_player.dart';
import 'package:flutter_test/flutter_test.dart';

class _Player extends DlnaFallbackPlayer {
  _Player() : super(onStopped: () {}, onFailed: (_) {}, airplay: true);
  final commands = <String>[];
  @override
  bool isActive = false;

  @override
  Future<bool> open(
    String url, {
    required String title,
    required String loadingText,
    required double volume,
    required bool muted,
    bool alwaysOnTop = false,
  }) async {
    commands.add('open $title $muted');
    return isActive = true;
  }

  @override
  Future<T?> invoke<T>(String method, [Object? arguments]) async {
    commands.add('$method $arguments');
    if (method == 'airplayState') return {'state': 1, 'position': 9.0} as T;
    return true as T;
  }

  @override
  Future<void> stop() async {
    isActive = false;
  }
}

void main() {
  test('Windows AirPlay HTTP 视频独立于 DLNA，保留静音及进度并报告结束', () async {
    final window = _Player();
    final player = WindowsAirplayPlayer(player: window);
    await player.invoke('setTitle', '测试');
    await player.invoke('setMute', true);
    await player.invoke('playUrl', {
      'generation': 7,
      'url': 'https://example.test/movie',
      'position': 8.0,
      'rate': 1.0,
    });
    await player.invoke('setRate', 0.0);
    expect(
      window.commands,
      containsAllInOrder([
        'open 测试 true',
        'dlnaSeek 8.0',
        'airplayRate 1.0',
        'airplayRate 0.0',
      ]),
    );
    expect(await player.playbackState(), {
      'generation': 7,
      'state': 1,
      'position': 9.0,
    });
    await player.invoke('close');
    expect((await player.playbackState())['state'], 2);
  });
}
