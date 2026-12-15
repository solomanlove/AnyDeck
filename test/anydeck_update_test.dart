import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:any_deck/app/config/app_build_version.dart';
import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/core/update/anydeck_release.dart';
import 'package:any_deck/core/update/app_update_controller.dart';
import 'package:any_deck/core/update/update_download_store.dart';
import 'package:any_deck/features/developer/widget/settings_developer_entry.dart';
import 'package:any_deck/features/widgets/dashboard_update_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:any_deck/app/settings/app_settings_controller.dart';

import 'support/dashboard_test_environment.dart';

// 使用发布包的命名约定构造夹具，Widget 测试不需要 GitHub 或系统浏览器。
const tag = 'v1.0.10';
const base = 'https://github.com/solomanlove/AnyDeck/releases/download/$tag/';
const arm = 'AnyDeck-macOS-arm64.dmg';
const intel = 'AnyDeck-macOS-x86_64.dmg';
const armZip = 'AnyDeck-macOS-arm64.zip';
const intelZip = 'AnyDeck-macOS-x86_64.zip';

AnyDeckRelease release(
  Abi abi, {
  List<String> files = const [arm, intel, armZip, intelZip],
}) => AnyDeckRelease.fromJson({
  'tag_name': tag,
  'assets': [
    for (final name in files)
      {
        'name': name,
        'browser_download_url': '$base$name',
        'digest': 'sha256:${'0' * 64}',
        'size': 100,
      },
  ],
}, abi);

Future<void> showUpdate(
  WidgetTester tester, {
  required String current,
  required Future<AnyDeckRelease> Function() check,
  required Future<bool> Function(Uri) open,
  AppUpdateController? controller,
  Future<void> Function()? quit,
  bool connecting = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [AppLocalizationsDelegate()],
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => DashboardUpdateDialog(
              openUri: open,
              controller:
                  controller ??
                  AppUpdateController(currentVersion: current, check: check),
              quit: quit ?? () async {},
            ),
          ),
          child: const Text('check'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('check'));
  if (connecting) {
    // 连接中的进度动画不会自行停下，只推进弹窗入场。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    return;
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('设置页展示本次 Flutter 构建注入的版本', (tester) async {
    final manifest = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version:\s*([^+\s]+)',
      multiLine: true,
    ).firstMatch(manifest)![1]!;
    expect(appBuildVersion, version);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWith(DashboardTestSettings.new),
        ],
        child: MaterialApp(
          localizationsDelegates: const [AppLocalizationsDelegate()],
          home: Scaffold(body: SettingsDeveloperEntry(onCheckUpdate: () {})),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('v$version'), findsOneWidget);
  });

  for (final entry in {Abi.macosArm64: arm, Abi.macosX64: intel}.entries) {
    test('${entry.key} 选择本架构 DMG', () {
      final found = release(entry.key);
      expect(found.installer, Uri.parse('$base${entry.value}'));
      expect(
        found.archive!.uri,
        Uri.parse('$base${entry.key == Abi.macosArm64 ? armZip : intelZip}'),
      );
    });
  }

  test('缺少发布摘要只能手动下载', () {
    final result = AnyDeckRelease.fromJson({
      'tag_name': tag,
      'assets': [
        {'name': arm, 'browser_download_url': '$base$arm'},
        {'name': armZip, 'browser_download_url': '$base$armZip', 'size': 100},
      ],
    }, Abi.macosArm64);
    expect(result.archive, isNull);
    expect(result.installer, Uri.parse('$base$arm'));
  });

  test('对应架构缺包时不提供其他架构的 DMG', () {
    expect(release(Abi.macosArm64, files: [intel]).installer, isNull);
  });
  test('Linux 不提供 macOS 安装包', () {
    expect(release(Abi.linuxX64).installer, isNull);
  });

  testWidgets('连接中不显示 0% 或重复下载，首批字节落盘后显示实际进度', (tester) async {
    var downloads = 0;
    final verified = Completer<File>();
    late void Function(int) report;
    final controller = AppUpdateController(
      currentVersion: '1.0.2',
      check: () async => release(Abi.macosArm64),
      download: (_, progress) {
        downloads++;
        report = progress;
        return verified.future;
      },
    );
    await showUpdate(
      tester,
      current: controller.currentVersion,
      check: controller.check,
      controller: controller,
      connecting: true,
      open: (_) async => false,
    );
    expect(find.text('Connecting to the update server…'), findsOneWidget);
    expect(find.textContaining('0%'), findsNothing);
    expect(controller.phase, UpdatePhase.connecting);
    await controller.checkForUpdate();
    expect(downloads, 1);
    report(0);
    await tester.pump();
    expect(find.textContaining('<1%'), findsOneWidget);
    report(22);
    await tester.pump();
    expect(find.textContaining('22%'), findsOneWidget);
    verified.complete(File('verified-fixture'));
    await tester.pumpAndSettle();
    expect(find.text('Restart and update'), findsOneWidget);
  });

  testWidgets('下载超时提示网络与代理，可通过浏览器获取同架构 DMG', (tester) async {
    Uri? opened;
    final controller = AppUpdateController(
      currentVersion: '1.0.2',
      check: () async => release(Abi.macosArm64),
      download: (_, _) async =>
          throw const UpdateDownloadInterrupted(0, timedOut: true),
    );
    await showUpdate(
      tester,
      current: controller.currentVersion,
      check: controller.check,
      controller: controller,
      open: (uri) async {
        opened = uri;
        return true;
      },
    );
    expect(find.textContaining('Download timed out'), findsOneWidget);
    expect(find.textContaining('0%'), findsNothing);
    expect(find.textContaining('system proxy'), findsOneWidget);
    expect(find.text('Resume download'), findsOneWidget);
    expect(find.text('Restart and update'), findsNothing);
    await tester.tap(find.text('Download installer'));
    await tester.pumpAndSettle();
    expect(opened, Uri.parse('$base$arm'));
  });

  testWidgets('版本检查超时后可打开官方发布页', (tester) async {
    Uri? opened;
    await showUpdate(
      tester,
      current: '1.0.2',
      check: () async => throw TimeoutException('lookup'),
      open: (uri) async {
        opened = uri;
        return true;
      },
    );
    expect(find.textContaining('Update check timed out'), findsOneWidget);
    await tester.tap(find.text('Open release page'));
    await tester.pumpAndSettle();
    expect(opened, AnyDeckRelease.latestPage);
  });

  testWidgets('下载中途超时保留进度，续传成功后清除超时提示', (tester) async {
    var attempts = 0;
    final controller = AppUpdateController(
      currentVersion: '1.0.2',
      check: () async => release(Abi.macosArm64),
      download: (_, _) async {
        if (attempts++ == 0) {
          throw const UpdateDownloadInterrupted(37, timedOut: true);
        }
        return File('verified-fixture');
      },
    );
    await showUpdate(
      tester,
      current: controller.currentVersion,
      check: controller.check,
      controller: controller,
      open: (_) async => false,
    );
    expect(
      find.textContaining('Download timed out. 37% saved'),
      findsOneWidget,
    );
    await tester.tap(find.text('Resume download'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(controller.timedOut, isFalse);
    expect(find.text('Restart and update'), findsOneWidget);
  });

  testWidgets('发现新版自动下载，校验完成且用户确认后才重启', (tester) async {
    final verified = Completer<File>();
    var downloads = 0;
    var restarts = 0;
    final controller = AppUpdateController(
      currentVersion: '1.0.2',
      check: () async => release(Abi.macosArm64),
      download: (asset, progress) {
        downloads++;
        expect(asset.uri, Uri.parse('$base$armZip'));
        progress(64);
        return verified.future;
      },
      install: (_, _, _, quit) async => quit(),
    );
    await showUpdate(
      tester,
      current: '1.0.2',
      check: controller.check,
      controller: controller,
      open: (_) => throw StateError('unexpected browser'),
      quit: () async {
        restarts++;
      },
    );
    expect(find.textContaining('64%'), findsOneWidget);
    expect(find.text('Restart and update'), findsNothing);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    verified.complete(File('verified-fixture'));
    await tester.tap(find.text('check'));
    await tester.pumpAndSettle();
    expect(downloads, 1);
    expect(restarts, 0);
    await tester.tap(find.text('Restart and update'));
    await tester.pumpAndSettle();
    expect(restarts, 1);
  });

  testWidgets('同版本可手动重下 DMG', (tester) async {
    Uri? opened;
    await showUpdate(
      tester,
      current: '1.0.10+3',
      check: () async => release(Abi.macosArm64),
      open: (uri) async {
        opened = uri;
        return true;
      },
    );
    expect(find.text('You are on the latest version'), findsOneWidget);
    expect(find.text('Restart and update'), findsNothing);
    await tester.tap(find.text('Download installer'));
    await tester.pumpAndSettle();
    expect(opened, Uri.parse('$base$arm'));
  });

  testWidgets('中断后弹窗显示已保存进度，可继续下载并等待用户重启', (tester) async {
    var downloads = 0;
    final controller = AppUpdateController(
      currentVersion: '1.0.2',
      check: () async => release(Abi.macosArm64),
      download: (_, _) async {
        if (downloads++ == 0) throw const UpdateDownloadInterrupted(36);
        return File('verified-fixture');
      },
    );
    await showUpdate(
      tester,
      current: '1.0.2',
      check: controller.check,
      controller: controller,
      open: (_) async => false,
    );
    expect(find.textContaining('36% saved'), findsOneWidget);
    expect(find.text('Restart and update'), findsNothing);
    await tester.tap(find.text('Resume download'));
    await tester.pumpAndSettle();
    expect(downloads, 2);
    expect(find.text('Restart and update'), findsOneWidget);
  });

  testWidgets('校验失败时不提供重启', (tester) async {
    final controller = AppUpdateController(
      currentVersion: '1.0.2',
      check: () async => release(Abi.macosArm64),
      download: (_, _) async => throw const FormatException('SHA-256'),
    );
    await showUpdate(
      tester,
      current: '1.0.2',
      controller: controller,
      check: controller.check,
      open: (_) async => false,
    );
    expect(find.text('Restart and update'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.textContaining('integrity check failed'), findsOneWidget);
  });

  test('安装预检失败清理临时包且不退出', () async {
    final dir = await Directory.systemTemp.createTemp('anydeck-update-test-');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final file = await File('${dir.path}/update.zip').create();
    var quit = false;
    final controller = AppUpdateController(
      currentVersion: '1.0.1',
      check: () async => release(Abi.macosArm64),
      download: (_, _) async => file,
      install: (_, _, _, _) async =>
          throw const ProcessException('helper', [], '', 9),
    );
    await controller.checkForUpdate();
    await controller.restart(() async {
      quit = true;
    });
    expect(controller.phase, UpdatePhase.installFailed);
    expect(quit, isFalse);
    expect(await file.exists(), isFalse);
  });

  testWidgets('开发版领先时不引导下载旧包', (tester) async {
    await showUpdate(
      tester,
      current: '1.1.0',
      check: () async => release(Abi.macosArm64),
      open: (_) async => true,
    );
    expect(
      find.text('Your version is ahead of the latest release'),
      findsOneWidget,
    );
    expect(find.text('Download installer'), findsNothing);
  });

  testWidgets('首轮查询失败后可重试并恢复更新结果', (tester) async {
    var attempts = 0;
    await showUpdate(
      tester,
      current: '1.0.2',
      check: () async {
        if (attempts++ == 0) throw const HttpException('test');
        return release(Abi.macosArm64, files: [arm]);
      },
      open: (_) async => true,
    );
    expect(find.text('Open release page'), findsOneWidget);
    expect(find.text('Download installer'), findsNothing);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('New version $tag found'), findsOneWidget);
  });

  testWidgets('浏览器启动失败后保留可复制的真实下载地址', (tester) async {
    await showUpdate(
      tester,
      current: '1.0.10',
      check: () async => release(Abi.macosArm64),
      open: (_) async => false,
    );
    await tester.tap(find.text('Download installer'));
    await tester.pumpAndSettle();
    expect(find.textContaining('$base$arm'), findsOneWidget);
    expect(find.text('Download installer'), findsOneWidget);
  });
}
