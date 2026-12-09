import 'dart:async';
import 'dart:io';

import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/settings/app_settings_controller.dart'
    show appSettingsProvider;
import 'package:any_deck/app/theme/app_theme.dart';
import 'package:any_deck/core/process/tool_path_resolver.dart';
import 'package:any_deck/core/process/tool_path_settings.dart';
import 'package:any_deck/features/overview/settings/tool_path_settings_catalog.dart';
import 'package:any_deck/features/overview/widget/tool_path_setting_field.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/dashboard_test_environment.dart';

/// 使用真实主题与临时可执行文件，验证目录入口跟随已应用工具的检测状态。
Widget _harness({
  String language = 'zh',
  Brightness brightness = Brightness.light,
  required Widget child,
}) => MaterialApp(
  locale: Locale(language),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: const [
    AppLocalizationsDelegate(),
    ...GlobalMaterialLocalizations.delegates,
  ],
  theme: buildAppTheme(brightness),
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

Finder _control(String tool, String action) =>
    find.byKey(ValueKey('tool-$action-$tool'));

Finder _warning(String tool) => find.byKey(ValueKey('tool-unavailable-$tool'));

void _expectOpenActions(WidgetTester tester, String tool, bool enabled) {
  for (final action in ['open-directory', 'open-terminal']) {
    expect(
      tester.widget<TextButton>(_control(tool, action)).onPressed,
      enabled ? isNotNull : isNull,
      reason: '$tool $action 应${enabled ? '可用' : '禁用'}',
    );
  }
}

/// 文件检查使用真实 I/O 队列；同时等待徽标和按钮到达一致状态。
Future<void> _waitForAvailability(
  WidgetTester tester,
  String tool, {
  required bool available,
}) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
    await tester.pump();
    final actionsEnabled = ['open-directory', 'open-terminal'].every(
      (action) =>
          tester.widget<TextButton>(_control(tool, action)).onPressed != null,
    );
    final warningVisible = _warning(tool).evaluate().isNotEmpty;
    if (actionsEnabled == available && warningVisible == !available) {
      await tester.pumpAndSettle();
      return;
    }
  }
  fail('$tool 的检测结果与目录按钮没有到达预期状态：available=$available');
}

Future<File> _executable(Directory directory, String tool) async {
  final file = await File(
    '${directory.path}/可执行 $tool${Platform.isWindows ? '.exe' : ''}',
  ).writeAsString('AnyDeck test executable');
  if (!Platform.isWindows) {
    expect((await Process.run('chmod', ['700', file.path])).exitCode, 0);
  }
  return file;
}

void main() {
  late Directory temporary;

  setUp(() {
    temporary = Directory.systemTemp.createTempSync('anydeck tool actions ');
  });

  tearDown(() => temporary.deleteSync(recursive: true));

  for (final language in ['zh', 'en']) {
    testWidgets('每个核心依赖在可用和缺失时均可悬停查看用途 $language', (tester) async {
      tester.view.physicalSize = const Size(360, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final zh = language == 'zh';
      final features = {
        'adb': 'Logcat',
        'hdc': 'HiLog',
        'ios': zh ? '应用文件' : 'app files',
        'scrcpy': zh ? '内置投屏' : 'built-in mirroring',
        'emulator': zh ? '冷启动' : 'cold boot',
        'avdmanager': zh ? '本地文件' : 'local files',
        'iproxy': zh ? '输入文字' : 'text input',
      };
      late File executable;
      await tester.runAsync(() async {
        executable = await _executable(temporary, 'tool');
      });
      for (final available in [false, true]) {
        await tester.pumpWidget(
          _harness(
            language: language,
            child: Column(
              children: [
                for (final tool in configurableToolNames)
                  ToolPathSettingField(
                    toolName: tool,
                    value: '',
                    resolvedPath: available ? executable.path : tool,
                    onChanged: (_) async {},
                    onOpen: (_) async {},
                  ),
              ],
            ),
          ),
        );
        for (final tool in configurableToolNames) {
          await _waitForAvailability(tester, tool, available: available);
          final l10n = tester.element(_control(tool, 'edit')).l10n;
          final message = l10n.t('toolPathImpact-$tool');
          expect(message, contains(features[tool]!));
          expect(find.text(message), findsNothing);
          final help = find.byTooltip(message);
          final title = find.text(l10n.t('toolPathTitle-$tool'));
          expect(tester.getCenter(help).dy, tester.getCenter(title).dy);
          expect(tester.getTopLeft(help).dx - tester.getTopRight(title).dx, 4);
        }
        // 在首张卡片模拟真实鼠标移入和移出，确认提示按需出现和消失。
        final message = tester
            .element(_control('adb', 'edit'))
            .l10n
            .t('toolPathImpact-adb');
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(find.byTooltip(message)));
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        expect(find.text(message), findsOneWidget);
        await mouse.moveTo(Offset.zero);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(find.text(message), findsNothing);
        await mouse.removePointer();
        expect(tester.takeException(), isNull);
      }
    });
  }

  for (final tool in configurableToolNames) {
    testWidgets('$tool 缺失或检测中禁用目录入口，可用后点击使用正确操作', (tester) async {
      late File executable;
      await tester.runAsync(() async {
        executable = await _executable(temporary, tool);
      });
      var resolvedPath = tool;
      late StateSetter update;
      final opened = <bool>[];
      await tester.pumpWidget(
        _harness(
          child: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return ToolPathSettingField(
                toolName: tool,
                value: '',
                resolvedPath: resolvedPath,
                onChanged: (_) async {},
                onOpen: (terminal) async => opened.add(terminal),
              );
            },
          ),
        ),
      );
      _expectOpenActions(tester, tool, false);
      await _waitForAvailability(tester, tool, available: false);
      expect(_control(tool, 'recheck'), findsOneWidget);
      expect(_control(tool, 'current'), findsNothing);
      await tester.tap(_control(tool, 'open-directory'));
      await tester.tap(_control(tool, 'open-terminal'));
      expect(opened, isEmpty);

      update(() => resolvedPath = executable.path);
      await tester.pump();
      _expectOpenActions(tester, tool, false);
      await _waitForAvailability(tester, tool, available: true);
      expect(_control(tool, 'recheck'), findsNothing);
      expect(_control(tool, 'current'), findsOneWidget);
      _expectOpenActions(tester, tool, true);
      await tester.tap(_control(tool, 'open-directory'));
      await _waitForAvailability(tester, tool, available: true);
      await tester.tap(_control(tool, 'open-terminal'));
      await _waitForAvailability(tester, tool, available: true);
      expect(opened, [false, true]);

      // 替换成缺失路径后，不能在新结果返回前继续使用旧路径的可用状态。
      update(() => resolvedPath = '${temporary.path}/missing-$tool');
      await tester.pump();
      _expectOpenActions(tester, tool, false);
      await _waitForAvailability(tester, tool, available: false);
      await tester.tap(_control(tool, 'open-directory'));
      await tester.tap(_control(tool, 'open-terminal'));
      expect(opened, [false, true]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('安装后重新检测只更新当前工具的自动路径，并保留输入草稿', (tester) async {
    // 注册不可执行的占位文件，避免本机已安装的工具影响初始状态。
    final placeholder = File('${temporary.path}/未安装.txt')..createSync();
    const tools = ['ios', 'scrcpy'];
    for (final tool in tools) {
      registerCustomToolPath(tool, placeholder.path);
      addTearDown(() => customToolPaths.remove(tool));
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWith(DashboardTestSettings.new),
        ],
        child: _harness(
          child: Builder(
            builder: (context) => Column(
              children: [
                for (final item in buildToolPathSettingsItems(context))
                  if (item.id == 'toolPath-ios' || item.id == 'toolPath-scrcpy')
                    item.child,
              ],
            ),
          ),
        ),
      ),
    );
    for (final tool in tools) {
      await _waitForAvailability(tester, tool, available: false);
    }
    final retry = _control('ios', 'recheck');
    final input = _control('ios', 'path');
    final title = find.text('iOS · go-ios');
    final warning = tester.getRect(_warning('ios'));
    expect(warning.top, greaterThan(tester.getBottomLeft(title).dy));
    expect(tester.getTopLeft(retry).dx - warning.right, 8);
    expect(
      tester.getCenter(retry).dy,
      tester.getCenter(_control('ios', 'edit')).dy,
    );
    expect(tester.getCenter(retry).dy, tester.getCenter(_warning('ios')).dy);
    final draft = '${temporary.path}/输入草稿';
    await tester.tap(_control('ios', 'edit'));
    await tester.pumpAndSettle();
    await tester.enterText(input, draft);
    await tester.tap(retry);
    await _waitForAvailability(tester, 'ios', available: false);

    late File executable;
    await tester.runAsync(() async {
      executable = await _executable(temporary, 'go-ios');
    });
    for (final tool in tools) {
      registerCustomToolPath(tool, executable.path);
    }
    await tester.tap(retry);
    await _waitForAvailability(tester, 'ios', available: true);

    expect(_control('ios', 'recheck'), findsNothing);
    expect(
      tester.widget<SelectableText>(_control('ios', 'current')).data,
      contains(executable.path),
    );
    expect(tester.widget<TextField>(input).controller!.text, draft);
    expect(
      tester.widget<TextButton>(_control('ios', 'reset')).onPressed,
      isNull,
    );
    expect(_warning('scrcpy'), findsOneWidget);
    _expectOpenActions(tester, 'scrcpy', false);
    expect(tester.takeException(), isNull);
  });

  testWidgets('选择与输入有效草稿保持置灰，保存恢复入口，恢复缺失默认路径再禁用', (tester) async {
    late File executable;
    await tester.runAsync(() async {
      executable = await _executable(temporary, 'hdc');
    });
    var applied = '';
    final saved = <String>[];
    await tester.pumpWidget(
      _harness(
        child: StatefulBuilder(
          builder: (context, update) => ToolPathSettingField(
            toolName: 'hdc',
            value: applied,
            resolvedPath: applied.isEmpty ? 'hdc' : applied,
            pickFile: () async => executable.path,
            onChanged: (path) async {
              final validated = await validateToolPath('hdc', path);
              saved.add(validated);
              update(() => applied = validated);
            },
            onOpen: (_) async {},
          ),
        ),
      ),
    );
    await _waitForAvailability(tester, 'hdc', available: false);
    await tester.tap(_control('hdc', 'edit'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<OutlinedButton>(_control('hdc', 'choose')).onPressed,
      isNotNull,
    );
    await tester.tap(_control('hdc', 'choose'));
    await _waitForAvailability(tester, 'hdc', available: false);
    expect(
      tester.widget<TextField>(_control('hdc', 'path')).controller!.text,
      executable.path,
    );
    await tester.enterText(_control('hdc', 'path'), '  ${executable.path}  ');
    await tester.pump();
    _expectOpenActions(tester, 'hdc', false);
    expect(saved, isEmpty);

    await tester.tap(_control('hdc', 'save'));
    await _waitForAvailability(tester, 'hdc', available: true);
    expect(saved, [executable.path]);
    _expectOpenActions(tester, 'hdc', true);
    await tester.tap(_control('hdc', 'edit'));
    await tester.pumpAndSettle();
    await tester.tap(_control('hdc', 'reset'));
    await _waitForAvailability(tester, 'hdc', available: false);
    expect(saved, [executable.path, '']);
    _expectOpenActions(tester, 'hdc', false);
    expect(tester.takeException(), isNull);
  });

  testWidgets('自定义路径修复后可手动复检，重复点击与前台切换正确更新目录入口', (tester) async {
    late File executable;
    await tester.runAsync(() async {
      executable = await _executable(temporary, 'ios');
    });
    executable.deleteSync();
    final lookup = Completer<void>();
    var rechecks = 0;
    await tester.pumpWidget(
      _harness(
        child: ToolPathSettingField(
          toolName: 'ios',
          value: executable.path,
          resolvedPath: executable.path,
          onRecheck: () {
            rechecks++;
            return lookup.future;
          },
          onChanged: (_) async {},
          onOpen: (_) async {},
        ),
      ),
    );
    await _waitForAvailability(tester, 'ios', available: false);
    await tester.runAsync(() => _executable(temporary, 'ios'));
    final retry = _control('ios', 'recheck');
    await tester.tap(retry);
    await tester.tap(retry);
    await tester.pump();
    expect(rechecks, 1);
    expect(tester.widget<TextButton>(retry).onPressed, isNull);
    _expectOpenActions(tester, 'ios', false);
    lookup.complete();
    await _waitForAvailability(tester, 'ios', available: true);
    expect(retry, findsNothing);
    executable.deleteSync();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    _expectOpenActions(tester, 'ios', false);
    await _waitForAvailability(tester, 'ios', available: false);

    await tester.runAsync(() => _executable(temporary, 'ios'));
    _expectOpenActions(tester, 'ios', false);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _waitForAvailability(tester, 'ios', available: true);
    _expectOpenActions(tester, 'ios', true);
    expect(tester.takeException(), isNull);
  });

  for (final language in ['zh', 'en']) {
    for (final brightness in Brightness.values) {
      testWidgets('工具缺失时 $language $brightness 窄窗口入口置灰，配置操作保留', (tester) async {
        tester.view.physicalSize = const Size(360, 850);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        var opened = false;
        await tester.pumpWidget(
          _harness(
            language: language,
            brightness: brightness,
            child: ToolPathSettingField(
              toolName: 'hdc',
              value: '${temporary.path}/missing-hdc',
              resolvedPath: '${temporary.path}/missing-hdc',
              onChanged: (_) async {},
              onOpen: (_) async => opened = true,
            ),
          ),
        );
        await _waitForAvailability(tester, 'hdc', available: false);
        _expectOpenActions(tester, 'hdc', false);
        expect(
          find.text(language == 'zh' ? '未检测到工具' : 'Tool not detected'),
          findsOneWidget,
        );
        expect(
          find.text(language == 'zh' ? '重新检测' : 'Re-check').hitTestable(),
          findsOneWidget,
        );
        final warning = tester.getRect(_warning('hdc'));
        final retry = tester.getRect(_control('hdc', 'recheck'));
        // 英文或放大字号下允许重检换行，换行后仍与警告左边缘对齐。
        if (retry.top >= warning.bottom) {
          expect(retry.left, warning.left);
          expect(retry.top - warning.bottom, 4);
        } else {
          expect(retry.left - warning.right, 8);
          expect(retry.center.dy, warning.center.dy);
        }
        expect(
          retry.bottom,
          lessThan(tester.getTopLeft(_control('hdc', 'edit')).dy),
        );
        await tester.tap(_control('hdc', 'edit'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<OutlinedButton>(_control('hdc', 'choose')).onPressed,
          isNotNull,
        );
        expect(
          tester.widget<FilledButton>(_control('hdc', 'save')).onPressed,
          isNotNull,
        );
        expect(
          tester.widget<TextButton>(_control('hdc', 'reset')).onPressed,
          isNotNull,
        );
        await tester.tap(_control('hdc', 'open-directory'));
        await tester.tap(_control('hdc', 'open-terminal'));
        expect(opened, isFalse);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
