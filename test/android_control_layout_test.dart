import 'dart:async';

import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/router/app_router.dart';
import 'package:any_deck/app/theme/app_theme.dart';
import 'package:any_deck/app/widget/app_dropdown.dart';
import 'package:any_deck/app/widget/app_toast.dart';
import 'package:any_deck/core/adb/adb_result.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/device_info/device_overview.dart';
import 'package:any_deck/core/device_share/device_share_provider.dart';
import 'package:any_deck/core/device_share/device_share_service.dart';
import 'package:any_deck/core/foldable/foldable_screen_controller.dart';
import 'package:any_deck/core/foldable/foldable_screen_service.dart';
import 'package:any_deck/core/foldable/foldable_screen_session.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/core/update/app_update_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_adb_service.dart';
import 'fixtures/foldable_screen_fixtures.dart';
import 'support/dashboard_test_environment.dart';
import 'support/popup_menu_ink_expectations.dart';

const _phone = DiscoveredDevice(id: 'control-layout', status: 'device');
const _switch = ValueKey('control-foldable-screen-toggle');

/// 控制页路由测试不应访问更新服务或启动宿主代理探测进程。
class _Updates extends AppUpdateController {
  @override
  Future<void> checkOnHome({required bool Function() enabled}) async {}
}

/// 只替换真机 Helper，保留实际能力探测、请求后的物理屏与主屏校验。
class _Session implements FoldableScreenSession {
  final requests = <int>[];
  final pending = Completer<void>();
  int? requested;
  @override
  bool get ownsOverride => requested != null;
  @override
  Future<void> requestState(int stateId) async {
    requests.add(stateId);
    await pending.future;
    requested = stateId;
  }

  @override
  Future<void> reset() async => requested = null;
  @override
  Future<void> close() => reset();

  String? output(String command) {
    final id = requested ?? 4;
    final panel = id == 1 ? '2001' : '2002';
    if (command == 'dumpsys display') {
      final display = honorFoldableScreenDisplayDump.replaceFirstMapped(
        RegExp('local:$panel[^\\n]+state OFF'),
        (match) => match[0]!.replaceFirst('state OFF', 'state ON'),
      );
      return '$display  mDisplayId=0\n  mPrimaryDisplayDevice=内置屏幕(local:$panel)\n';
    }
    return switch (command) {
      'cmd device_state print-states' => honorFoldableScreenStates,
      'cmd device_state state' =>
        "Committed state: DeviceState{identifier=$id, name='CURRENT'}\n"
            '${ownsOverride ? "Override state: DeviceState{identifier=$id, name='OVERRIDE'}" : ''}',
      'dumpsys package com.android.shell' =>
        'android.permission.CONTROL_DEVICE_STATE: granted=true',
      _ => null,
    };
  }
}

/// 从设备路由加载完整控制页，同时隔离 ADB 与宿主机探测。
class _Registry extends DeviceRegistryNotifier {
  _Registry(this.online);
  final bool online;

  @override
  List<RegisteredDevice> build() => [
    RegisteredDevice(
      id: _phone.id,
      serial: _phone.id,
      model: 'AnyDeck test phone',
      status: online ? 'device' : 'offline',
      isOnline: online,
    ),
  ];
}

/// 记录真实控件送出的参数，用于验证相邻输入框和提交按钮正确配对。
class _ControlAdb extends FakeAdbService {
  _ControlAdb(this.session);
  final _Session? session;
  final commands = <List<String>>[];

  @override
  Future<AdbResult> shellArgs(
    String deviceId,
    List<String> args, {
    Duration timeout = const Duration(seconds: 15),
  }) {
    commands.add([deviceId, ...args]);
    final output = session?.output(args.join(' '));
    if (output != null) {
      return Future.value(AdbResult(exitCode: 0, stdout: output, stderr: ''));
    }
    return super.shellArgs(deviceId, args, timeout: timeout);
  }
}

Future<_ControlAdb> _openControl(
  WidgetTester tester, {
  required Size size,
  required AppLocalizations l10n,
  required Brightness brightness,
  bool online = true,
  _Session? session,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final adb = _ControlAdb(session);
  final sharing = DeviceShareService(adb);
  addTearDown(sharing.dispose);
  final overview = DeviceOverview.fromJson({
    'serial': _phone.id,
    'name': 'AnyDeck test phone',
    'resolution': '1080x2400 (440dpi)',
    'fontScale': '1x',
  });
  final container = ProviderContainer(
    overrides: [
      ...dashboardTestPlatformOverrides(),
      appUpdateControllerProvider.overrideWith((ref) => _Updates()),
      adbServiceProvider.overrideWithValue(adb),
      if (session != null)
        foldableScreenServiceProvider(_phone.id).overrideWith((ref) {
          final service = FoldableScreenService(
            adb,
            _phone.id,
            sessionFactory: () async => session,
          );
          ref.onDispose(() => unawaited(service.dispose()));
          return service;
        }),
      deviceShareServiceProvider.overrideWithValue(sharing),
      deviceRegistryProvider.overrideWith(() => _Registry(online)),
      discoveredDevicesProvider.overrideWith(
        (ref) => Stream.value(online ? [_phone] : []),
      ),
      deviceOverviewProvider(
        _phone.id,
      ).overrideWith((ref) => Stream.value(overview)),
      cachedDeviceOverviewProvider(
        _phone.id,
      ).overrideWith((ref) async => overview),
      isDeviceRootProvider(_phone.id).overrideWith((ref) async => false),
    ],
  );
  addTearDown(() async {
    AppToast.dismiss();
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pump();
  });
  final router = container.read(appRouterProvider)
    ..go('/devices/${_phone.id}/control');
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        locale: l10n.locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizationsDelegate(),
          ...GlobalMaterialLocalizations.delegates,
        ],
        theme: buildAppTheme(brightness),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return adb;
}

const _quickGroups = {
  'controlDeviceInteraction': [
    'deviceSettings',
    'inputText',
    'controlShowNotifications',
    'expandSettings',
    'focus',
    'lockScreen',
    'remoteController',
  ],
  'controlSystemToggles': [
    'wifiToggle',
    'airplaneModeToggle',
    'mobileDataToggle',
    'talkbackToggle',
    'autoRotateToggle',
  ],
  'controlMirrorCapture': [
    'screenMirror',
    'screenshot',
    'screenRecord',
    'cameraTitle',
    'audioOnlyMirror',
  ],
};

/// 按实际按钮区域验证组成员、换行留白及文字完整性，兼容实心和描边状态。
void _expectQuickGroups(WidgetTester tester, AppLocalizations l10n) {
  final groupBounds = <Rect>[];
  for (final group in _quickGroups.entries) {
    final groupFinder = find.byKey(ValueKey(group.key));
    final bounds = tester.getRect(groupFinder);
    groupBounds.add(bounds);
    final title = find.descendant(
      of: groupFinder,
      matching: find.text(l10n.t(group.key)),
    );
    expect(title, findsOneWidget);
    final buttonBounds = <Rect>[];
    for (final key in group.value) {
      final label = find.descendant(
        of: groupFinder,
        matching: find.text(l10n.t(key)),
      );
      expect(label, findsOneWidget, reason: key);
      final paragraph = tester.renderObject<RenderParagraph>(label);
      expect(paragraph.didExceedMaxLines, isFalse, reason: key);
      final button = find.ancestor(
        of: label,
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      );
      final rect = tester.getRect(button);
      expect(bounds.contains(rect.center), isTrue, reason: key);
      expect(
        rect.top,
        greaterThanOrEqualTo(tester.getBottomLeft(title).dy),
        reason: key,
      );
      expect(buttonBounds.any(rect.overlaps), isFalse, reason: key);
      buttonBounds.add(rect);
    }
  }
  for (var i = 1; i < groupBounds.length; i++) {
    expect(groupBounds[i].left, closeTo(groupBounds.first.left, 1));
    expect(groupBounds[i].top - groupBounds[i - 1].bottom, closeTo(12, 0.1));
  }
}

/// 同名「设置自定义值」均与各自输入框同行，点击后检查实际模拟 ADB 调用。
Future<void> _expectCustomInputs(
  WidgetTester tester,
  AppLocalizations l10n,
  _ControlAdb adb,
) async {
  final inputs = find.byType(TextField);
  final submit = find.widgetWithText(OutlinedButton, l10n.t('setCustomLabel'));
  expect(inputs, findsNWidgets(3));
  expect(submit, findsNWidgets(2));
  final examples = [
    ('1.15', ['settings', 'put', 'system', 'font_scale', '1.15']),
    ('800x1200', ['wm', 'size', '800x1200']),
  ];
  for (var i = 0; i < examples.length; i++) {
    final field = inputs.at(i);
    final button = submit.at(i);
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    final fieldRect = tester.getRect(field);
    final buttonRect = tester.getRect(button);
    expect(buttonRect.center.dy, closeTo(fieldRect.center.dy, 2));
    expect(buttonRect.left - fieldRect.right, inInclusiveRange(0, 16));
    await tester.enterText(field, examples[i].$1);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(adb.commands.last, [_phone.id, ...examples[i].$2]);
  }
}

void main() {
  for (final language in ['zh', 'en']) {
    testWidgets('未投屏时控制页可切换荣耀内外屏、互斥录屏并长按恢复 $language', (tester) async {
      final session = _Session();
      final l10n = AppLocalizations(Locale(language));
      // 模拟只打开主窗口时桌面插件返回的未配对状态。
      const channels = MethodChannel('mixin.one/desktop_multi_window/channels');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channels, (
        call,
      ) async {
        if (call.method == 'invokeMethod') {
          throw PlatformException(code: 'CHANNEL_UNREGISTERED');
        }
        return null;
      });
      await _openControl(
        tester,
        size: Size(language == 'zh' ? 1100 : 700, 580),
        l10n: l10n,
        brightness: language == 'zh' ? Brightness.light : Brightness.dark,
        session: session,
      );
      final button = find.byKey(_switch);
      final group = find.byKey(const ValueKey('controlMirrorCapture'));
      expect(find.descendant(of: group, matching: button), findsOneWidget);
      final badge = find.byKey(
        const ValueKey('mirror-foldable-automatic-badge'),
      );
      expect(badge, findsOneWidget);
      expect(
        find.text(language == 'zh' ? '切换到内屏' : 'Switch to inner screen'),
        findsOneWidget,
      );
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pump();
      expect(session.requests, [1]);
      expect(tester.widget<OutlinedButton>(button).enabled, isFalse);
      final record = find.widgetWithText(
        OutlinedButton,
        l10n.t('screenRecord'),
      );
      expect(tester.widget<OutlinedButton>(record).enabled, isFalse);
      session.pending.complete();
      await tester.pumpAndSettle();
      expect(badge, findsNothing);
      expect(
        find.text(language == 'zh' ? '切换到外屏' : 'Switch to outer screen'),
        findsOneWidget,
      );
      expect(tester.widget<OutlinedButton>(record).enabled, isTrue);
      await tester.longPress(button);
      await tester.pumpAndSettle();
      expect(badge, findsOneWidget);
      expect(session.ownsOverride, isFalse);
      expect(session.requests, [1]);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (size, language, brightness) in [
    (const Size(1100, 780), 'zh', Brightness.light),
    (const Size(700, 400), 'en', Brightness.dark),
  ]) {
    testWidgets('Android 控制页分组、输入与电源滚动入口 $size $language', (tester) async {
      final l10n = AppLocalizations(Locale(language));
      final adb = await _openControl(
        tester,
        size: size,
        l10n: l10n,
        brightness: brightness,
      );
      for (final key in [
        'deviceActions',
        'deeplink',
        'layoutHelper',
        'systemSettings',
        'wifiPasswordTitle',
        'certManagerTitle',
        'powerTitle',
      ]) {
        expect(find.text(l10n.t(key)), findsWidgets, reason: key);
      }
      _expectQuickGroups(tester, l10n);
      expect(find.byKey(_switch), findsNothing);
      final fontLabel = tester.getRect(find.text(l10n.t('fontScaleLabel')));
      final firstPreset = tester.getRect(
        find.widgetWithText(OutlinedButton, '0.80'),
      );
      if (size.width == 700) {
        expect(fontLabel.left, closeTo(firstPreset.left, 1));
        expect(fontLabel.bottom, lessThan(firstPreset.top));
      } else {
        expect(fontLabel.right, lessThan(firstPreset.left));
        expect(fontLabel.top, lessThan(firstPreset.bottom));
      }
      final inputButton = find.text(l10n.t('inputText'));
      await tester.ensureVisible(inputButton);
      await tester.tap(inputButton);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text(l10n.t('cancel')));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      await _expectCustomInputs(tester, l10n, adb);
      final rootHint = find.text(l10n.t('wifiPasswordNoRoot'));
      expect(
        tester.renderObject<RenderParagraph>(rootHint).didExceedMaxLines,
        isFalse,
      );
      final last = find.text(l10n.t('rebootSideloadAutoReboot'));
      await tester.ensureVisible(last);
      await tester.pumpAndSettle();
      expect(last.hitTestable(), findsOneWidget);
      expect(
        tester.renderObject<RenderParagraph>(last).didExceedMaxLines,
        isFalse,
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final width in [1800.0, 820.0]) {
    testWidgets('动画倍率与批量操作在各自所在行上下对齐 $width', (tester) async {
      final l10n = AppLocalizations(const Locale('zh'));
      await _openControl(
        tester,
        size: Size(width, 900),
        l10n: l10n,
        brightness: Brightness.light,
      );
      final selectors = find.byType(AppDropdownButton<double>);
      expect(selectors, findsNWidgets(3));
      final controls = [
        for (var i = 0; i < 3; i++) tester.getRect(selectors.at(i)),
        for (final key in ['disableAllAnimations', 'resetAllAnimations'])
          tester.getRect(
            find.descendant(
              of: find.ancestor(
                of: find.text(l10n.t(key)),
                matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
              ),
              matching: find.byType(Material),
            ),
          ),
      ];
      var runs = 1;
      for (var i = 1; i < controls.length; i++) {
        final prev = controls[i - 1];
        final next = controls[i];
        expect(next.height, closeTo(controls.first.height, 0.01));
        if (next.left < prev.right) {
          expect(next.top, greaterThanOrEqualTo(prev.bottom + 8));
          runs++;
        } else {
          expect(next.top, closeTo(prev.top, 0.01));
          expect(next.bottom, closeTo(prev.bottom, 0.01));
        }
      }
      expect(runs, width == 1800 ? equals(1) : greaterThan(1));
    });
  }

  testWidgets('动画倍率两侧均可按压并从完整外框展开菜单', (tester) async {
    await _openControl(
      tester,
      size: const Size(1280, 900),
      l10n: AppLocalizations(const Locale('zh')),
      brightness: Brightness.light,
    );
    final selector = find.byType(AppDropdownButton<double>).first;
    await Scrollable.ensureVisible(tester.element(selector), alignment: 0.5);
    await tester.pumpAndSettle();
    await expectDropdownTriggerInk(
      tester,
      selector: selector,
      frame: find.ancestor(of: selector, matching: find.byType(Material)).first,
      menuSurface: find
          .ancestor(of: find.text('0.5x').last, matching: find.byType(ListView))
          .first,
    );
  });

  testWidgets('Android 离线时保留设备操作分组并阻止点击', (tester) async {
    final l10n = AppLocalizations(const Locale('zh'));
    final adb = await _openControl(
      tester,
      size: const Size(700, 400),
      l10n: l10n,
      brightness: Brightness.light,
      online: false,
      session: _Session(),
    );
    expect(find.byKey(_switch), findsNothing);
    expect(adb.commands.any((args) => args.contains('device_state')), isFalse);
    expect(find.text(l10n.t('offlineControlWarning')), findsOneWidget);
    final input = find.text(l10n.t('inputText'));
    await tester.ensureVisible(input);
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(input));
    await tester.pumpAndSettle();
    expect(input.hitTestable(), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
