import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/l10n/tables/app_l10n_settings.dart';
import 'package:any_deck/app/theme/app_theme.dart';
import 'package:any_deck/features/overview/settings/settings_item.dart';
import 'package:any_deck/features/overview/settings/settings_workspace.dart';
import 'package:any_deck/features/widgets/dashboard_header_bar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind, PointerScrollEvent;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 只替换设置业务控件，检验真实导航、搜索定位和滚动恢复。
Widget _harness(String language, Brightness brightness) => MaterialApp(
  locale: Locale(language),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: const [
    AppLocalizationsDelegate(),
    ...GlobalMaterialLocalizations.delegates,
  ],
  theme: buildAppTheme(brightness),
  home: Scaffold(
    body: Builder(
      builder: (context) => SettingsWorkspace(
        cardBuilder: (title, children) =>
            Card(child: Column(children: [Text(title), ...children])),
        items: [
          for (final category in SettingsCategory.values)
            SettingsItem(
              id: category.name,
              category: category,
              section: context.l10n.t(category.labelKey),
              title: '${category.name} setting',
              child: SizedBox(
                height: 800,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Text('${category.name} control'),
                ),
              ),
            ),
          const SettingsItem(
            id: 'sound',
            category: SettingsCategory.mirroring,
            section: 'Audio',
            title: 'Audio forwarding',
            description: 'Forward device audio to host speakers',
            keywords: '声音 音量 sound volume',
            child: SizedBox(
              height: 80,
              child: Text('Audio forwarding control'),
            ),
          ),
          const SettingsItem(
            id: 'shortcut-action',
            category: SettingsCategory.shortcuts,
            section: 'Actions',
            title: 'Keyboard shortcuts',
            searchLabels: ['Take screenshot'],
            searchAliases: {'⌘⌥S': 'Take screenshot'},
            child: Column(
              children: [
                SizedBox(height: 1200),
                Text('Take screenshot'),
                SizedBox(height: 200),
              ],
            ),
          ),
        ],
      ),
    ),
  ),
);

/// 检查实际输入装饰在聚焦前后均沿用 Tab 的导航圆角。
void _expectSearchRadius(WidgetTester tester, {required bool focused}) {
  final search = find.byKey(const ValueKey('settings-search'));
  final decorator = tester.widget<InputDecorator>(
    find.descendant(of: search, matching: find.byType(InputDecorator)),
  );
  final navigation = tester.widget<Material>(
    find
        .descendant(
          of: find.byKey(const ValueKey('settings-nav-general')),
          matching: find.byType(Material),
        )
        .first,
  );
  final decoration = decorator.decoration;
  final border =
      (focused ? decoration.focusedBorder : decoration.enabledBorder) ??
      decoration.border;
  expect(decorator.isFocused, focused);
  expect((border! as OutlineInputBorder).borderRadius, navigation.borderRadius);
}

void main() {
  testWidgets('标题栏拖选搜索词和拖动窗口各自响应鼠标', (tester) async {
    const channel = MethodChannel('window_manager');
    final calls = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(_harness('en', Brightness.light));

    final search = find.byKey(const ValueKey('settings-search'));
    await tester.enterText(search, 'audio forwarding');
    await tester.pumpAndSettle();
    final editor = find.descendant(
      of: search,
      matching: find.byType(EditableText),
    );
    await tester.dragFrom(
      tester.getRect(editor).centerLeft + const Offset(1, 0),
      const Offset(44, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    final controller = tester.widget<TextField>(search).controller!;
    expect(controller.selection.textInside(controller.text), isNotEmpty);
    expect(calls, isEmpty);

    await tester.dragFrom(
      tester.getCenter(find.text('Settings')),
      const Offset(44, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(calls, contains('startDragging'));
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  for (final width in [1000.0, 480.0]) {
    testWidgets('分类与搜索结果能从最右边拖到底且末项贴底 $width', (tester) async {
      tester.view.physicalSize = Size(width, 420);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_harness('zh', Brightness.light));

      final workspace = tester.getRect(find.byType(SettingsWorkspace));
      Future<void> dragScrollbarToEnd(Finder view) async {
        final bounds = tester.getRect(view);
        expect(bounds.bottomRight, workspace.bottomRight);
        final position = tester
            .state<ScrollableState>(
              find.descendant(of: view, matching: find.byType(Scrollable)),
            )
            .position;
        expect(position.maxScrollExtent, greaterThan(0));

        // 轻滚使桌面滑块显现，再从窗口最右侧用鼠标拖动实际滑块。
        position.jumpTo(1);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        final mouse = await tester.startGesture(
          Offset(workspace.right - 1, bounds.top + 16),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await mouse.moveBy(const Offset(0, 24));
        // 增加手机标签页分类后，窄窗搜索项高度不同，先让中途拖动更新滚动范围。
        await tester.pump();
        await mouse.moveTo(bounds.bottomRight - const Offset(1, 1));
        await mouse.up();
        await tester.pumpAndSettle();
        expect(position.extentAfter, 0);
      }

      final category = find.byKey(const ValueKey('settings-content-general'));
      final card = find.byType(Card);
      expect(
        workspace.right - tester.getRect(card).right,
        width < 900 ? 16 : 24,
      );
      await dragScrollbarToEnd(category);
      expect(tester.getRect(card).bottom, workspace.bottom);

      await tester.enterText(
        find.byKey(const ValueKey('settings-search')),
        'setting',
      );
      await tester.pumpAndSettle();
      final results = find.byKey(const ValueKey('settings-search-results'));
      await dragScrollbarToEnd(results);
      final last = find.byKey(const ValueKey('settings-result-about'));
      expect(tester.getRect(last).bottom, workspace.bottom);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  }

  for (final (width, language, scale) in [
    (1200.0, 'zh', 1.0),
    (320.0, 'en', 1.6),
  ]) {
    testWidgets('设置标题栏右侧可直接输入并跨分类搜索 $width', (tester) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(_harness(language, Brightness.light));

      final header = find.byType(DashboardHeaderBar);
      final search = find.byKey(const ValueKey('settings-search'));
      expect(search, findsOneWidget);
      expect(find.descendant(of: header, matching: search), findsOneWidget);
      final bounds = tester.getRect(header);
      final field = tester.getRect(search);
      final title = find.text(AppLocalizations(Locale(language)).t('settings'));
      expect(field.left, greaterThan(tester.getRect(title).right));
      expect(bounds.right - field.right, closeTo(28, 0.01));
      expect(field.center.dy, closeTo(bounds.center.dy, 1));

      // 通过鼠标聚焦后直接发送输入，避免 enterText 自动聚焦掩盖点击问题。
      await tester.tap(search, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.hasAnyClients, isTrue);
      tester.testTextInput.enterText('sound');
      await tester.pumpAndSettle();
      final result = find.byKey(const ValueKey('settings-result-sound'));
      expect(result.hitTestable(), findsOneWidget);
      await tester.tap(result);
      await tester.pumpAndSettle();
      expect(
        find.text('Audio forwarding control').hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('多空格动作搜索仍定位到快捷键具体行', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_harness('en', Brightness.light));
    await tester.enterText(
      find.byKey(const ValueKey('settings-search')),
      'Take   screenshot',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('settings-result-shortcut-action')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Take screenshot').hitTestable(), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('settings-search')),
      '⌘⌥S',
    );
    await tester.pumpAndSettle();
    expect(find.text('Take screenshot'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('settings-result-shortcut-action')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Take screenshot').hitTestable(), findsOneWidget);
  });

  test('搜索忽略大小写、支持多词与描述，新增文案中英文完整', () {
    const item = SettingsItem(
      id: 'audio',
      category: SettingsCategory.mirroring,
      section: 'Audio',
      title: 'Forwarding',
      description: 'host speakers',
      keywords: '声音 sound',
      child: SizedBox(),
    );
    expect(item.matches('  SOUND   host ', 'Mirroring'), isTrue);
    expect(item.matches('声音', 'Mirroring'), isTrue);
    expect(item.matches('sound missing', 'Mirroring'), isFalse);
    for (final key in settingsZh.keys.where(
      (key) => key.startsWith('settings'),
    )) {
      expect(settingsEn[key], isNotNull, reason: key);
    }
    expect(SettingsCategory.values, contains(SettingsCategory.desktopExtensions));
    final aboutKey = SettingsCategory.about.labelKey;
    expect(settingsZh[aboutKey], '关于');
    expect(settingsEn[aboutKey], 'About');
  });

  for (final language in ['zh', 'en']) {
    for (final brightness in Brightness.values) {
      testWidgets('分类导航、搜索定位、清除与空结果 $language $brightness', (tester) async {
        tester.view.physicalSize = const Size(1200, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(_harness(language, brightness));
        for (final category in SettingsCategory.values) {
          await tester.tap(
            find.byKey(ValueKey('settings-nav-${category.name}')),
          );
          await tester.pumpAndSettle();
          expect(find.text('${category.name} control'), findsOneWidget);
        }
        final search = find.byKey(const ValueKey('settings-search'));
        _expectSearchRadius(tester, focused: false);
        await tester.enterText(search, '声音');
        await tester.pumpAndSettle();
        _expectSearchRadius(tester, focused: true);
        expect(
          find.byKey(const ValueKey('settings-result-sound')),
          findsOneWidget,
        );
        expect(find.text('about control'), findsNothing);
        await tester.tap(find.byKey(const ValueKey('settings-result-sound')));
        await tester.pumpAndSettle();
        _expectSearchRadius(tester, focused: false);
        expect(
          find.text('Audio forwarding control').hitTestable(),
          findsOneWidget,
        );
        expect(tester.widget<TextField>(search).controller!.text, isEmpty);
        await tester.enterText(search, 'Take screenshot');
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('settings-result-shortcut-action')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Take screenshot').hitTestable(), findsOneWidget);
        await tester.enterText(search, 'not-existing-setting');
        await tester.pumpAndSettle();
        expect(
          find.text(
            language == 'zh'
                ? '未找到匹配的设置，请尝试其他关键词'
                : 'No matching settings. Try another keyword.',
          ),
          findsOneWidget,
        );
        await tester.tap(
          find.byTooltip(language == 'zh' ? '清除搜索' : 'Clear search'),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('settings-content-shortcuts')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final scale in [1.0, 1.6]) {
    testWidgets('窄屏选中线跟随文字高度且与正文留出间距 $scale', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(_harness('zh', Brightness.light));
      final tab = find.byKey(const ValueKey('settings-tab-general'));
      final label = find.descendant(of: tab, matching: find.byType(Text));
      final indicator = find.descendant(
        of: tab,
        matching: find.byType(Container),
      );
      final bottom = tester.getBottomLeft(indicator).dy;
      // 扣除下划线自身的 2px，检查文字行框与线条间距。
      expect(bottom - 2 - tester.getBottomLeft(label).dy, closeTo(2, 0.01));
      expect(bottom, lessThan(tester.getBottomLeft(tab).dy));
    });
  }

  testWidgets('窄屏滚轮和箭头只移动 Tab，搜索与缩放保持目标分类可见', (tester) async {
    tester.view.physicalSize = const Size(420, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_harness('en', Brightness.dark));
    await tester.pumpAndSettle();

    final tabs = find.byKey(const ValueKey('settings-tabs'));
    final next = find.byKey(const ValueKey('settings-tabs-next'));
    final back = find.byKey(const ValueKey('settings-tabs-back'));
    final general = find.byKey(const ValueKey('settings-tab-general'));
    final content = find.text('general control');
    final origin = tester.getTopLeft(content);
    final start = tester.getTopLeft(general).dx;
    expect(back, findsNothing);
    expect(tester.getSize(tabs).height, 44);
    // 箭头隐藏时，首尾文字与窄屏正文的 16px 边距对齐。
    final firstLabel = find.descendant(of: general, matching: find.byType(Text));
    expect(tester.getTopLeft(firstLabel).dx, 16);
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(tabs),
        scrollDelta: const Offset(0, 100),
      ),
    );
    await tester.pumpAndSettle();
    final offset = tester.getTopLeft(general).dx;
    expect(offset, lessThan(start));
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(general).dx, lessThan(offset));
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(general).dx, closeTo(offset, 1));
    expect(tester.getTopLeft(content), origin);

    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(tabs),
        scrollDelta: const Offset(-80, 0),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(general).dx, closeTo(start - 20, 1));
    await tester.tap(general);
    await tester.pumpAndSettle();
    expect(back, findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey('settings-search')),
      'about',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-result-about')));
    await tester.pumpAndSettle();
    final about = find.byKey(const ValueKey('settings-tab-about'));
    expect(about.hitTestable(), findsOneWidget);
    expect(next, findsNothing);
    expect(find.text('about control'), findsOneWidget);
    final lastLabel = find.descendant(of: about, matching: find.byType(Text));
    expect(tester.getTopRight(lastLabel).dx, 420 - 16);

    tester.view.physicalSize = const Size(900, 800);
    await tester.pumpAndSettle();
    expect(tabs, findsNothing);
    expect(find.byKey(const ValueKey('settings-nav-general')), findsOneWidget);
    tester.view.physicalSize = const Size(400, 800);
    await tester.pumpAndSettle();
    expect(about.hitTestable(), findsOneWidget);
    expect(next, findsNothing);
  });

  testWidgets('分类独立保留滚动位置，宽窄切换与横向 Tab 导航保留状态', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_harness('en', Brightness.light));
    final general = find.byKey(const ValueKey('settings-content-general'));
    await tester.drag(general, const Offset(0, -180));
    await tester.pumpAndSettle();
    final before = tester.getTopLeft(find.text('general control')).dy;
    await tester.enterText(
      find.byKey(const ValueKey('settings-search')),
      'no-match',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('general control')).dy, before);
    await tester.tap(find.byKey(const ValueKey('settings-nav-receivers')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-nav-general')));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('general control')).dy, before);
    tester.view.physicalSize = const Size(420, 800);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('settings-category-navigation')),
      findsNothing,
    );
    final receivers = find.byKey(const ValueKey('settings-tab-receivers'));
    await tester.ensureVisible(receivers);
    await tester.pumpAndSettle();
    await tester.tap(receivers);
    await tester.pumpAndSettle();
    expect(find.text('receivers control'), findsOneWidget);
    tester.view.physicalSize = const Size(1200, 800);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('settings-category-navigation')),
      findsOneWidget,
    );
    expect(find.text('receivers control'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
