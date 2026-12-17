import 'dart:async';

import 'package:any_deck/core/dlna/dlna_window_readiness.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('窗口通道暂未注册时重试，延迟就绪后成功', () async {
    var attempts = 0;
    expect(
      await waitForDlnaWindowReady(() async {
        attempts++;
        if (attempts < 3) throw StateError('not registered');
        return true;
      }, interval: Duration.zero),
      isTrue,
    );
    expect(attempts, 3);
  });

  test('窗口始终未就绪或通道不返回时均有总时限', () async {
    for (final probe in <Future<bool?> Function()>[
      () async => false,
      () => Completer<bool?>().future,
    ]) {
      expect(
        await waitForDlnaWindowReady(
          probe,
          timeout: const Duration(milliseconds: 30),
          interval: const Duration(milliseconds: 5),
        ),
        isFalse,
      );
    }
  });

  test('首个窗口通道无响应时先回收，再使用就绪的第二个窗口', () async {
    final events = <String>[];
    var count = 0;
    final result = await startDlnaWindow<int>(
      create: () async {
        events.add('create ${++count}');
        return count;
      },
      probe: (id) async => id == 1 ? Completer<bool>().future : true,
      discard: (id) async => events.add('discard $id'),
      isCurrent: () => true,
      attemptTimeout: const Duration(milliseconds: 30),
    );
    expect(result, 2);
    expect(events, ['create 1', 'discard 1', 'create 2']);
  });

  test('两次握手均失败后停止重建并回收两个窗口', () async {
    final discarded = <int>[];
    var count = 0;
    final result = await startDlnaWindow<int>(
      create: () async => ++count,
      probe: (_) async => false,
      discard: (id) async => discarded.add(id),
      isCurrent: () => true,
      attemptTimeout: const Duration(milliseconds: 20),
    );
    expect(result, isNull);
    expect(discarded, [1, 2]);
  });

  test('换源或停止后丢弃迟到的就绪响应，不再创建窗口', () async {
    var current = true;
    var count = 0;
    final discarded = <int>[];
    final result = await startDlnaWindow<int>(
      create: () async => ++count,
      probe: (_) async {
        current = false;
        return true;
      },
      discard: (id) async => discarded.add(id),
      isCurrent: () => current,
    );
    expect(result, isNull);
    expect(discarded, [1]);
    expect(count, 1);
  });
}
