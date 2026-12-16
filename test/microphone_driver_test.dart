// 驱动管理回归。所有写入仅发生在临时目录，禁止向系统请求真实授权。
import 'dart:async';
import 'dart:io';

import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/widget/compact_switch.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/core/scrcpy/device_capture_compatibility.dart';
import 'package:any_deck/core/virtual_microphone/microphone_driver.dart';
import 'package:any_deck/core/virtual_microphone/microphone_installer.dart';
import 'package:any_deck/features/control/widgets/virtual_microphone_controls.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('等待授权时不重复发起操作，取消、失败和卸载后回读状态', () async {
    final pending = Completer<MicResult>();
    final calls = <MicAction>[];
    var checks = 0;
    final scope = ProviderContainer(
      overrides: [
        micInstallerProvider.overrideWithValue((action) async {
          calls.add(action);
          return switch (action) {
            MicAction.install => pending.future,
            MicAction.update => throw const ProcessException('test', []),
            MicAction.uninstall => MicResult.done,
          };
        }),
        micDriverProvider.overrideWith((_) async {
          checks++;
          return MicDriver.missing;
        }),
      ],
    );
    addTearDown(scope.dispose);
    scope.listen(micDriverProvider, (_, _) {});
    await scope.read(micDriverProvider.future);
    final operations = scope.read(micOperationProvider.notifier);
    final install = operations.run(MicAction.install);
    expect(scope.read(micOperationProvider).busy, isTrue);
    await operations.run(MicAction.install);
    expect(calls, [MicAction.install]);
    pending.complete(MicResult.cancelled);
    await install;
    await scope.read(micDriverProvider.future);
    expect(scope.read(micOperationProvider).message, 'micCancelled');
    await operations.run(MicAction.update);
    await scope.read(micDriverProvider.future);
    expect(scope.read(micOperationProvider).message, 'micDriverFailed');
    await operations.run(MicAction.uninstall);
    await scope.read(micDriverProvider.future);
    expect(scope.read(micOperationProvider).message, 'micRemoved');
    expect(checks, 4);
  });

  testWidgets('无手机时也能更新和卸载，回读未加载时提示重启', (tester) async {
    var driver = MicDriver.update;
    final calls = <MicAction>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          micDriverProvider.overrideWith((_) async => driver),
          micInstallerProvider.overrideWithValue((action) async {
            calls.add(action);
            driver = action == MicAction.uninstall
                ? MicDriver.missing
                : MicDriver.restart;
            return MicResult.done;
          }),
        ],
        child: const MaterialApp(
          locale: Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: [
            AppLocalizationsDelegate(),
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: Scaffold(
            body: SizedBox(
              width: 340,
              child: VirtualMicrophoneControls(deviceId: null),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('coreaudiod'), findsNothing);
    await tester.tap(find.text('更新麦克风扩展'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('virtual-microphone-enable')),
        matching: find.textContaining('Core Audio'),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('系统声音会短暂中断'), findsOneWidget);
    expect(find.text('sudo killall coreaudiod'), findsOneWidget);
    expect(find.textContaining('重启 Mac'), findsOneWidget);
    await tester.tap(find.text('卸载麦克风扩展'));
    await tester.pumpAndSettle();
    expect(find.text('安装麦克风扩展'), findsOneWidget);
    expect(find.textContaining('coreaudiod'), findsNothing);
    expect(calls, [MicAction.update, MicAction.uninstall]);
  });

  testWidgets('英文深色窄窗可在共享禁用时复制命令，刷新就绪后恢复开关和说明', (tester) async {
    var driver = MicDriver.restart;
    final copies = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copies.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          micDriverProvider.overrideWith((_) async => driver),
          captureHostSupportedProvider.overrideWithValue(true),
          captureSdkProvider('phone').overrideWith((_) async => 30),
          deviceOnlineProvider('phone').overrideWith((_) => true),
        ],
        child: MaterialApp(
          theme: ThemeData.dark(),
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizationsDelegate(),
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: const Scaffold(
            body: SizedBox(
              width: 340,
              child: SingleChildScrollView(
                child: VirtualMicrophoneControls(deviceId: 'phone'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('virtual-microphone-enable'));
    expect(tester.widget<CompactSwitchTile>(toggle).onChanged, isNull);
    expect(find.textContaining('Audio will stop briefly'), findsOneWidget);
    expect(find.textContaining('restart your Mac'), findsOneWidget);
    expect(copies, isEmpty);
    await tester.tap(find.text('Copy Command'));
    await tester.pumpAndSettle();
    expect(copies, ['sudo killall coreaudiod']);
    expect(find.text('Command copied to clipboard'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));

    driver = MicDriver.ready;
    final refresh = find.byTooltip('Refresh driver status');
    await tester.ensureVisible(refresh);
    await tester.tap(refresh);
    await tester.pumpAndSettle();
    expect(find.textContaining('coreaudiod'), findsNothing);
    expect(find.text('Copy Command'), findsNothing);
    expect(find.textContaining('Capture starts immediately'), findsOneWidget);
    expect(tester.widget<CompactSwitchTile>(toggle).onChanged, isNotNull);
    expect(tester.widget<CompactSwitchTile>(toggle).value, isFalse);
  });

  test('内嵌驱动支持含引号路径、安装、失败回滚、更新和卸载', () async {
    final tmp = await Directory.systemTemp.createTemp('anydeck-mic-');
    addTearDown(() => tmp.delete(recursive: true));
    final resources = "${tmp.path}/AnyDeck's Mac 中文.app/Contents/Resources";
    final build = await Process.run('/bin/bash', [
      'script/build_microphone.sh',
      resources,
    ]);
    expect(build.exitCode, 0, reason: build.stderr.toString());
    expect(File('$resources/AnyDeckMicrophone.pkg').existsSync(), isFalse);
    final source = '$resources/$micBundleName';
    final hashes = [
      for (final path in [
        'Info.plist',
        'MacOS/AnyDeckMicrophone',
        '_CodeSignature/CodeResources',
      ])
        sha256
            .convert(File('$source/Contents/$path').readAsBytesSync())
            .toString(),
    ];
    // 测试保留实际的 AppleScript 参数引用，去掉管理员请求，目标固定在本次临时目录下。
    final script = micAuthorization.replaceFirst(
      ' with administrator privileges',
      '',
    );
    final local = micTransaction.replaceFirst(
      'hal=/Library/Audio/Plug-Ins/HAL',
      r'hal="$6/HAL"',
    );
    expect(script, isNot(contains('administrator privileges')));
    expect(local, isNot(contains('/Library/Audio')));
    Future<ProcessResult> run(
      String action, {
      String? code,
      bool corrupt = false,
    }) => Process.run('/usr/bin/osascript', [
      '-e',
      script,
      code ?? local,
      action,
      source,
      corrupt ? 'bad' : hashes.first,
      hashes[1],
      hashes[2],
      tmp.path,
    ]);
    final installed = Directory('${tmp.path}/HAL/$micBundleName');
    final install = await run('install');
    expect(install.exitCode, 0, reason: install.stderr.toString());
    expect(installed.existsSync(), isTrue);
    final marker = File('${installed.path}/old')..writeAsStringSync('v1');
    expect((await run('update', corrupt: true)).exitCode, isNot(0));
    expect(marker.existsSync(), isTrue);
    final rollback = local.replaceFirst(r'mv "$new" "$target"', 'exit 1');
    expect((await run('update', code: rollback)).exitCode, isNot(0));
    expect(marker.existsSync(), isTrue);
    final update = await run('update');
    expect(update.exitCode, 0, reason: update.stderr.toString());
    expect(marker.existsSync(), isFalse);
    expect((await run('uninstall')).exitCode, 0);
    expect(installed.existsSync(), isFalse);
  }, skip: !Platform.isMacOS);
}
