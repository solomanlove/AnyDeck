import 'dart:async';
import 'dart:io';

import 'package:any_deck/app/settings/app_settings_controller.dart';
import 'package:any_deck/app/widget/app_toast.dart';
import 'package:any_deck/core/adb/adb_result.dart';
import 'package:any_deck/core/harmony/hdc_service.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/core/scrcpy/embedded_scrcpy_service.dart';
import 'package:any_deck/core/scrcpy/scrcpy_keycode_helper.dart';
import 'package:any_deck/features/control/controller/mirror_input_controller.dart';
import 'package:any_deck/features/control/widgets/mirror_keyboard_input.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/shortcut_test_fixture.dart';

/// 记录 control socket 的实际二进制报文，不接触系统剪贴板或真实手机。
class _Mirror extends Fake implements EmbeddedScrcpyService {
  final messages = <Uint8List>[];
  bool connected = true;

  @override
  Future<bool> sendControl({
    required String deviceId,
    required Uint8List controlMessage,
  }) async {
    messages.add(controlMessage);
    return connected;
  }
}

/// 延迟第一笔文字，验证连续选词时 HDC 命令不会并发执行。
class _Hdc extends Fake implements HdcService {
  late final first = Completer<void>();
  final texts = <String>[];

  @override
  Future<AdbResult> inputText(String deviceId, String text) async {
    texts.add(text);
    if (texts.length == 1) await first.future;
    return const AdbResult(exitCode: 0, stdout: '', stderr: '');
  }
}

void main() {
  late _Mirror mirror;
  late _Hdc hdc;
  late MirrorInputController input;
  late ProviderContainer container;
  var exits = 0;
  setUp(() {
    mirror = _Mirror();
    hdc = _Hdc();
    exits = 0;
  });

  Future<void> mount(
    WidgetTester tester, {
    int? sdk,
    bool harmony = false,
    String language = 'zh',
    Brightness brightness = Brightness.light,
  }) async {
    container = ProviderContainer(
      overrides: [
        appSettingsProvider.overrideWith(ShortcutTestSettings.new),
        deviceSdkVersionProvider.overrideWith((ref, deviceId) => sdk),
        embeddedScrcpyServiceProvider.overrideWithValue(mirror),
        hdcServiceProvider.overrideWithValue(hdc),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(AppToast.dismiss);
    await tester.pumpWidget(
      shortcutTestApp(
        container: container,
        language: language,
        brightness: brightness,
        child: Consumer(
          builder: (context, ref, _) {
            input = MirrorInputController(ref, 'phone', isHarmony: harmony);
            return MirrorKeyboardInput(
              input: input,
              isFullScreen: true,
              onEscapePressed: () => exits++,
              children: const [
                Positioned.fill(child: ColoredBox(color: Colors.black)),
              ],
            );
          },
        ),
      ),
    );
    await tester.pump();
    expect(tester.testTextInput.hasAnyClients, isTrue);
  }

  void compose(WidgetTester tester) {
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'zhong',
        selection: TextSelection.collapsed(offset: 5),
        composing: TextRange(start: 0, end: 5),
      ),
    );
  }

  testWidgets('其他窗口关闭同步时丢弃拼音，重新开启后焦点保留且只发送新内容', (tester) async {
    final platform = ShortcutPlatformMocks()..setUp();
    addTearDown(platform.tearDown);
    await mount(tester);
    final settings = container.read(appSettingsProvider.notifier);
    compose(tester);
    await tester.pump();
    await settings.setMirrorInputSync(false);
    await tester.pump();
    expect(tester.testTextInput.hasAnyClients, isFalse);
    expect(find.byType(TextField), findsNothing);
    expect(mirror.messages, isEmpty);
    await settings.setMirrorInputSync(true);
    await tester.pump();
    await tester.pump();
    expect(tester.testTextInput.hasAnyClients, isTrue);
    expect(tester.testTextInput.editingState?['text'], isEmpty);
    tester.testTextInput.enterText('新的词');
    await tester.pump();
    expect(mirror.messages, [
      ScrcpyKeycodeHelper.serializeSetClipboard('新的词', paste: true),
    ]);
  });

  testWidgets('鸿蒙关闭同步时取消排队的上屏文字，仍能输入英文', (tester) async {
    final platform = ShortcutPlatformMocks()..setUp();
    addTearDown(platform.tearDown);
    await mount(tester, harmony: true);
    tester.testTextInput.enterText('第一笔');
    await tester.pump();
    tester.testTextInput.enterText('仍在排队');
    await tester.pump();
    await container
        .read(appSettingsProvider.notifier)
        .setMirrorInputSync(false);
    await tester.pump();
    expect(tester.testTextInput.hasAnyClients, isFalse);
    hdc.first.complete();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA, character: 'a');
    await tester.pump();
    expect(hdc.texts, ['第一笔', 'a']);
    expect(mirror.messages, isEmpty);
  });

  testWidgets('窄窗口右下角选词时拼音框可见，确认后隐藏且不影响画面点击', (tester) async {
    tester.view.physicalSize = const Size(180, 300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await mount(tester, brightness: Brightness.dark);
    await tester.tapAt(const Offset(175, 295));
    await tester.pump();
    compose(tester);
    await tester.pump();
    final field = find.byType(TextField);
    final opacity = find.ancestor(of: field, matching: find.byType(Opacity));
    expect(tester.widget<Opacity>(opacity.first).opacity, 1);
    final rect = tester.getRect(field);
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(180));
    expect(rect.top, greaterThan(200));
    expect(rect.bottom, lessThanOrEqualTo(300));
    tester.testTextInput.enterText('中');
    await tester.pump();
    await tester.pump();
    expect(tester.widget<Opacity>(opacity.first).opacity, 0);
    await tester.tapAt(rect.center);
    await tester.pump();
    expect(tester.testTextInput.hasAnyClients, isTrue);
  });

  testWidgets('取消选词及失焦不会把拼音发给手机，ESC 只在组词结束后退出全屏', (tester) async {
    await mount(tester, brightness: Brightness.dark);
    compose(tester);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    tester.testTextInput.enterText('');
    await tester.pump();
    expect(exits, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(exits, 1);
    compose(tester);
    await tester.pump();
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    expect(mirror.messages, isEmpty);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
  });

  testWidgets('无 SDK 缓存时重复选相同的词照常上屏，折叠的 composing 范围视为已确认', (tester) async {
    await mount(tester);
    for (var i = 0; i < 2; i++) {
      compose(tester);
      await tester.pump();
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '中',
          selection: TextSelection.collapsed(offset: 1),
          composing: TextRange.collapsed(1),
        ),
      );
      await tester.pump();
    }
    final paste = ScrcpyKeycodeHelper.serializeSetClipboard('中', paste: true);
    expect(mirror.messages, [paste, paste]);
  });

  testWidgets('Android 7 的可打印 ASCII 遵循 300 字节上限，换行和长文本用粘贴', (tester) async {
    await mount(tester, sdk: 24);
    for (final text in ['a' * 300, 'a' * 301, ' a\nb ', '🖥️']) {
      expect(await input.sendText(text), isNull);
    }
    expect(mirror.messages, [
      ScrcpyKeycodeHelper.serializeTextEvent('a' * 300),
      for (final text in ['a' * 301, ' a\nb ', '🖥️'])
        ScrcpyKeycodeHelper.serializeSetClipboard(text, paste: true),
    ]);
    expect(await input.sendText('汉' * 90000), MirrorInputNotice.tooLarge);
    expect(mirror.messages, hasLength(4));
    mirror.connected = false;
    expect(await input.sendText('断线'), MirrorInputNotice.failed);
  });

  testWidgets('旧 Android 仅更新手机剪贴板，并以英文提示手动粘贴', (tester) async {
    await mount(tester, sdk: 23, language: 'en');
    tester.testTextInput.enterText('你好');
    await tester.pump();
    await tester.pump();
    expect(mirror.messages, [ScrcpyKeycodeHelper.serializeSetClipboard('你好')]);
    expect(find.textContaining('Long-press'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('HarmonyOS 整段提交、等待期间合并后续文本，不发送 Android 剪贴板报文', (tester) async {
    await mount(tester, harmony: true);
    compose(tester);
    await tester.pump();
    expect(hdc.texts, isEmpty);
    for (final text in ['中文', 'A', '，你好']) {
      tester.testTextInput.enterText(text);
      await tester.pump();
    }
    expect(hdc.texts, ['中文']);
    hdc.first.complete();
    await tester.pump();
    expect(hdc.texts, ['中文', 'A，你好']);
    expect(mirror.messages, isEmpty);
  });

  testWidgets('读取电脑剪贴板期间失焦又重新点击画面，过期内容不会写入新输入框', (tester) async {
    await mount(tester);
    final clipboard = Completer<Object?>();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      return call.method == 'Clipboard.getData' ? clipboard.future : null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await pressShortcut(
      tester,
      LogicalKeyboardKey.keyV,
      modifiers: [LogicalKeyboardKey.controlLeft],
    );
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    await tester.tapAt(const Offset(120, 120));
    await tester.pump();
    expect(tester.testTextInput.hasAnyClients, isTrue);
    clipboard.complete({'text': '旧输入框的文本'});
    await tester.pump();
    expect(mirror.messages.where((message) => message[0] != 0), isEmpty);
  });

  test('HDC CLI 正常执行和设备报错回显都不会把文本写入日志', () async {
    // 用 echo 回显参数，模拟 CLI 正常响应及带原文的 [Fail] 结果。
    final logs = <String>[];
    final service = HdcService(
      executable: '/bin/echo',
      onLog: (message, {tag = '', level = ''}) => logs.add(message),
    );
    for (final command in [
      "uitest uiInput text '输入内容'",
      "uinput -K -t '[Fail] secret'",
    ]) {
      final result = await service.run(['-t', 'phone', 'shell', command]);
      expect(result.isSuccess, !command.contains('[Fail]'));
    }
    expect(logs, isEmpty);
    await service.run(['-t', 'phone', 'shell', 'getprop']);
    expect(logs.single, contains('getprop'));
  }, skip: !File('/bin/echo').existsSync());

  test('HDC 文本命令超时时隐藏正文，其他命令仍有诊断信息', () async {
    final logs = <String>[];
    final service = HdcService(
      onLog: (message, {tag = '', level = ''}) => logs.add(message),
    );
    for (final command in [
      "uitest uiInput text '测试内容'",
      "uinput -K -t 'sensitive'",
      'getprop',
    ]) {
      final result = await service.shell(
        'phone',
        command,
        timeout: Duration.zero,
      );
      expect(result.exitCode, 124);
      expect(result.stderr, isNot(contains('测试内容')));
      expect(result.stderr, isNot(contains('sensitive')));
    }
    expect(logs.join(), isNot(contains('测试内容')));
    expect(logs.join(), isNot(contains('sensitive')));
    expect(logs.last, contains('getprop'));
  });
}
