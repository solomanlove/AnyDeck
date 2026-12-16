import 'package:any_deck/app/theme/app_theme_colors.dart';
import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/window/mirror/ios_mirror_toolbar.dart';
import 'package:any_deck/app/window/mirror/mirror_toolbar_button.dart';
import 'package:any_deck/features/control/whiteboard/mirror_whiteboard_controller.dart';
import 'package:any_deck/core/ios/ios_control_provider.dart';
import 'package:any_deck/core/ios/ios_mirror_service.dart';
import 'package:any_deck/core/ios/ios_usb_mirror_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 无真机测试 iOS 能力入口、状态门禁和两套主题/语言，防止再次混入 Android 操作。
void main() {
  for (final locale in ['zh', 'en']) {
    for (final brightness in Brightness.values) {
      testWidgets('$locale $brightness shows only supported iOS actions', (
        tester,
      ) async {
        var ready = false;
        var screenshots = 0;
        var saved = 0;
        final whiteboard = MirrorWhiteboardController();
        addTearDown(whiteboard.dispose);
        final calls = <String>[];
        final container = ProviderContainer(
          overrides: [
            iosControlCallProvider.overrideWithValue((
              udid,
              action, [
              args = const {},
            ]) async {
              calls.add('$action:${args['name'] ?? ''}');
              return {'ready': ready, 'width': 375, 'height': 667};
            }),
          ],
        );
        var disposed = false;
        addTearDown(() {
          if (!disposed) container.dispose();
        });
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: Locale(locale),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizationsDelegate(),
                ...GlobalMaterialLocalizations.delegates,
              ],
              theme: ThemeData(brightness: brightness),
              home: Scaffold(
                body: IosMirrorToolbar(
                  deviceId: 'phone',
                  onScreenshot: () => screenshots++,
                  onSaveScreenshot: () => saved++,
                  whiteboard: whiteboard,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final buttons = tester
            .widgetList<MirrorToolbarButton>(find.byType(MirrorToolbarButton))
            .toList();
        expect(buttons, hasLength(9));
        // 检查实际绘制的字形，防止部分按钮重新混入粗线或实心图标。
        final icons = tester.widgetList<Icon>(
          find.descendant(
            of: find.byType(MirrorToolbarButton),
            matching: find.byType(Icon),
          ),
        );
        expect(icons, hasLength(buttons.length));
        for (final icon in icons) {
          expect(icon.icon?.fontFamily, MirrorToolIcons.power.fontFamily);
          expect(icon.size, MirrorToolIcon.size);
        }
        expect(buttons.take(5).every((b) => b.onPressed == null), true);
        expect(buttons.last.onPressed, isNotNull);
        expect(find.byIcon(MirrorToolIcons.crosshair), findsNothing);
        expect(
          find.byKey(const ValueKey('ios-usb-record-toggle')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('mirror-whiteboard-toggle')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('ios-control-toggle')),
          findsOneWidget,
        );
        expect(
          tester.getCenter(find.byIcon(MirrorToolIcons.camera)).dy,
          lessThan(
            tester
                .getCenter(find.byKey(const ValueKey('ios-control-toggle')))
                .dy,
          ),
        );
        final record = find.byKey(const ValueKey('ios-usb-record-toggle'));
        final brush = find.byKey(const ValueKey('mirror-whiteboard-toggle'));
        // 两套主题下均只在白板展开时高亮整个操作组。
        final group = find.byKey(const ValueKey('mirror-whiteboard-group'));
        expect(tester.widget<Material>(group).color, Colors.transparent);
        expect(tester.getCenter(record).dy, lessThan(tester.getCenter(brush).dy));
        await tester.tap(
          find.byKey(const ValueKey('mirror-whiteboard-toggle')),
        );
        await tester.pump();
        expect(whiteboard.active, isTrue);
        expect(
          tester.widget<Material>(group).color,
          Theme.of(tester.element(group)).navigationSelectedBackground,
        );
        expect(
          find.descendant(
            of: group,
            matching: find.byKey(const ValueKey('mirror-whiteboard-clear')),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('mirror-whiteboard-color')),
          findsOneWidget,
        );
        await tester.tap(find.byIcon(MirrorToolIcons.camera));
        await tester.longPress(find.byIcon(MirrorToolIcons.camera));
        expect(screenshots, 1);
        expect(saved, 1);

        // USB 转发音量直接作用于当前设备的播放输出，无需启动 WDA。
        final steps = <bool>[];
        final messenger = tester.binding.defaultBinaryMessenger;
        const channel = IosUsbMirrorService.channel;
        messenger.setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'adjustVolume');
          expect(call.arguments['udid'], 'phone');
          steps.add(call.arguments['increase'] as bool);
          return steps.length == 1 ? 90 : 100;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final frames = container.read(iosUsbFrameProvider('phone').notifier);
        frames.update({'audioPreviewActive': true});
        await tester.pump();
        await tester.tap(find.byIcon(MirrorToolIcons.volume1));
        await tester.pumpAndSettle();
        expect(find.textContaining('90%'), findsOneWidget);
        await tester.tap(find.byIcon(MirrorToolIcons.volume2));
        await tester.pumpAndSettle();
        expect(find.textContaining('100%'), findsOneWidget);
        expect(steps, [false, true]);
        expect(calls.where((call) => call.startsWith('button:')), isEmpty);
        await tester.pump(const Duration(seconds: 2));
        frames.update({'audioPreviewActive': false});

        ready = true;
        await container.read(iosControlProvider('phone').notifier).refresh();
        await tester.pump();
        await tester.tap(find.byIcon(MirrorToolIcons.circle));
        await tester.pump();
        expect(calls, contains('button:home'));
        await tester.tap(find.byIcon(MirrorToolIcons.volume2));
        await tester.pump();
        await tester.tap(find.byIcon(MirrorToolIcons.volume1));
        await tester.pump();
        expect(
          calls,
          containsAllInOrder(['button:volumeUp', 'button:volumeDown']),
        );
        expect(steps, hasLength(2));
        final volume = tester.widget<MirrorToolbarButton>(
          find.ancestor(
            of: find.byIcon(MirrorToolIcons.volume2),
            matching: find.byType(MirrorToolbarButton),
          ),
        );
        expect(volume.onPointerDown, isNull);
        expect(volume.onLongPress, isNull);

        ready = false;
        await container.read(iosControlProvider('phone').notifier).refresh();
        await tester.pump();
        expect(
          tester
              .widgetList<MirrorToolbarButton>(find.byType(MirrorToolbarButton))
              .take(5)
              .every((b) => b.onPressed == null),
          true,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        disposed = true;
      });
    }
  }

  testWidgets('control failure opens a scrollable error dialog', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        iosControlCallProvider.overrideWithValue((
          udid,
          action, [
          args = const {},
        ]) async {
          if (action == 'start') {
            throw StateError('WDA diagnostic details');
          }
          return {'ready': false};
        }),
      ],
    );
    var disposed = false;
    addTearDown(() {
      if (!disposed) container.dispose();
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: [
            AppLocalizationsDelegate(),
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: Scaffold(
            body: IosMirrorToolbar(
              deviceId: 'phone',
              onScreenshot: _noop,
              onSaveScreenshot: _noop,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ios-control-toggle')));
    await tester.pump();
    await tester.pump();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.byType(SelectableText), findsOneWidget);
    expect(find.textContaining('WDA diagnostic details'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    disposed = true;
  });
}

void _noop() {}
