import 'package:any_deck/app/settings/app_settings.dart';
import 'package:any_deck/app/settings/app_settings_controller.dart';
import 'package:any_deck/core/adb/adb_result.dart';
import 'package:any_deck/core/layout_inspector/layout_inspector_service.dart';
import 'package:any_deck/core/layout_inspector/layout_node.dart';
import 'package:any_deck/features/control/guides/mirror_bounds.dart';
import 'package:any_deck/features/control/guides/mirror_guides.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_adb_service.dart';
import 'support/shortcut_test_fixture.dart';

/// 模拟设备返回空树，记录清理动作。
class _EmptyTree extends FakeAdbService {
  final calls = <List<String>>[];
  @override
  Future<AdbResult> shellArgs(
    String deviceId,
    List<String> args, {
    Duration timeout = const Duration(seconds: 15),
  }) {
    calls.add(args);
    return super.shellArgs(deviceId, args, timeout: timeout);
  }
}

/// 使用真实偏好加载和广播，跳过与投屏无关的接收端探测。
class _Settings extends AppSettingsController {
  @override
  Future<void> ensureReceiverNames() async {}
}

/// 隔离 Widget 测试的虚拟时钟与磁盘偏好初始化。
class _DisplaySettings extends AppSettingsController {
  @override
  AppSettings build() => const AppSettings(mirrorGuides: 3);

  void showBounds() => state = state.copyWith(mirrorGuides: 4);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final platform = ShortcutPlatformMocks();
  setUp(platform.setUp);
  tearDown(platform.tearDown);

  ProviderContainer scope() {
    final container = ProviderContainer(
      overrides: [appSettingsProvider.overrideWith(_Settings.new)],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('Android 布局读取失败也清理独立文件', () async {
    final adb = _EmptyTree();
    await expectLater(
      LayoutInspectorService(adb).captureMirrorBounds('test', harmony: false),
      throwsA(anything),
    );
    final path = adb.calls.first.last;
    expect(path, startsWith('/data/local/tmp/anydeck_mirror_'));
    expect(adb.calls.last, ['rm', '-f', path]);
  });

  test('三个开关独立保存和广播，重启恢复组合', () async {
    final container = scope();
    final settings = container.read(appSettingsProvider.notifier);
    await settings.settingsLoaded;
    expect(container.read(appSettingsProvider).mirrorGuides, 0);
    for (final guide in MirrorGuide.values) {
      await settings.setMirrorGuide(guide, true);
    }
    await settings.setMirrorGuide(MirrorGuide.pointer, false);
    expect(
      platform.channelCalls
          .where((c) => c['method'] == 'update_mirror_guides')
          .map((c) => c['arguments']),
      [1, 3, 7, 5],
    );
    expect(
      (await SharedPreferences.getInstance()).getInt('settings.mirrorGuides'),
      5,
    );
    final next = scope();
    await next.read(appSettingsProvider.notifier).settingsLoaded;
    expect(next.read(appSettingsProvider).mirrorGuides, 5);
  });

  test('布局按屏幕裁剪和去重，忽略满屏及无效节点', () {
    final root = LayoutNode({'bounds': '[0,0][100,200]'});
    for (final value in ['[-1,10][50,250]', '[0,10][50,200]', 'bad']) {
      root.children.add(LayoutNode({'bounds': value}));
    }
    expect(normalizedBounds(root, const Size(100, 200)), [
      const Rect.fromLTRB(0, .05, .5, 1),
    ]);
  });

  testWidgets('iOS 等待 WDA，就绪后显示快照，关闭后取消订阅', (tester) async {
    var reads = 0;
    var disposed = false;
    final container = ProviderContainer(
      overrides: [
        appSettingsProvider.overrideWith(_DisplaySettings.new),
        mirrorBoundsProvider.overrideWith((ref, source) {
          expect(source.ios, isTrue);
          reads++;
          ref.onDispose(() => disposed = true);
          return Stream.value([const Rect.fromLTWH(.1, .1, .5, .5)]);
        }),
      ],
    );
    addTearDown(container.dispose);
    (container.read(appSettingsProvider.notifier) as _DisplaySettings)
        .showBounds();
    Widget app(bool ready) => shortcutTestApp(
      container: container,
      child: MirrorGuides(
        deviceId: 'ios',
        pixels: const Size(400, 800),
        ios: true,
        ready: ready,
      ),
    );
    await tester.pumpWidget(app(false));
    expect(reads, 0);
    expect(find.text('暂时无法读取控件边界'), findsOneWidget);
    await tester.pumpWidget(app(true));
    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(find.text('暂时无法读取控件边界'), findsNothing);
    await tester.pumpWidget(app(false));
    await tester.pump();
    expect(disposed, isTrue);
  });

  testWidgets('按画面像素换算并透传手势，抬起自动清除', (tester) async {
    final container = ProviderContainer(
      overrides: [appSettingsProvider.overrideWith(_DisplaySettings.new)],
    );
    addTearDown(container.dispose);
    var taps = 0;
    await tester.pumpWidget(
      shortcutTestApp(
        container: container,
        child: Center(
          child: SizedBox(
            width: 100,
            height: 200,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => taps++,
              child: const MirrorGuides(pixels: Size(400, 800)),
            ),
          ),
        ),
      ),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(MirrorGuides)),
    );
    await tester.pump();
    expect(find.text('X 200   Y 400'), findsOneWidget);
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(taps, 1);
    expect(find.text('X 200   Y 400'), findsNothing);
  });
}
