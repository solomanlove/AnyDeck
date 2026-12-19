import 'package:any_deck/app/theme/app_theme.dart';
import 'package:any_deck/app/widget/compact_switch.dart';
import 'package:any_deck/app/window/widget/desktop_workspace_surface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// 对比实际构建的桌面主题，保留系统字体、窗口操作和材质合成方式。
void main() {
  for (final brightness in Brightness.values) {
    test('$brightness 下所有主色的通用页面和设备管理配色一致', () {
      for (final color in AppThemeColor.values) {
        List<Color?> palette(TargetPlatform platform) {
          debugDefaultTargetPlatformOverride = platform;
          final base = buildAppTheme(brightness, themeColor: color);
          return [
            for (final theme in [base, buildDeviceWorkspaceTheme(base)]) ...[
              theme.scaffoldBackgroundColor,
              theme.navigationSurface,
              theme.navigationForeground,
              theme.cardTheme.color,
              theme.dividerTheme.color,
              theme.colorScheme.onSurface,
              theme.colorScheme.onSurfaceVariant,
              theme.colorScheme.primary,
              theme.colorScheme.outlineVariant,
              theme.deviceSelectionBackground,
              theme.textTheme.titleLarge?.color,
              theme.textTheme.bodyMedium?.color,
              theme.textTheme.labelSmall?.color,
              theme.appColors.mutedForeground,
            ],
          ];
        }

        try {
          final mac = palette(TargetPlatform.macOS);
          expect(palette(TargetPlatform.windows), mac, reason: color.name);
          expect(palette(TargetPlatform.linux), mac, reason: color.name);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      }
    });

    testWidgets('$brightness 下工作区使用相同叠色，macOS 和 Linux 模糊背景', (tester) async {
      await _comparePlatforms(tester, brightness, (theme) async {
        final box = tester.widget<DecoratedBox>(
          find
              .descendant(
                of: find.byType(DesktopWorkspaceSurface),
                matching: find.byType(DecoratedBox),
              )
              .first,
        );
        expect(
          (box.decoration as BoxDecoration).color,
          theme.appColors.glassSurface,
        );
        expect(
          find.byType(BackdropFilter),
          theme.platform != TargetPlatform.windows
              ? findsOneWidget
              : findsNothing,
        );
      });
    });

    testWidgets('$brightness 下自适应开关样式一致，保留主色、点击和外层平台', (tester) async {
      await _comparePlatforms(tester, brightness, (theme) async {
        final control = find.byType(Switch);
        final local = Theme.of(tester.element(control));
        expect(local.platform, TargetPlatform.macOS);
        expect(local.colorScheme.primary, theme.colorScheme.primary);
        expect(
          Theme.of(tester.element(find.byType(DesktopWorkspaceSurface)))
              .platform,
          theme.platform,
        );
        await tester.tap(control);
        await tester.pumpAndSettle();
        expect(tester.widget<Switch>(control).value, isTrue);
      });
    });
  }
}

// 每个平台重新挂载窗口，避免前一个主题的动画或开关状态影响断言。
Future<void> _comparePlatforms(
  WidgetTester tester,
  Brightness brightness,
  Future<void> Function(ThemeData) check,
) async {
  try {
    for (final platform in [TargetPlatform.macOS, TargetPlatform.windows, TargetPlatform.linux]) {
      debugDefaultTargetPlatformOverride = platform;
      final theme = buildAppTheme(brightness, themeColor: AppThemeColor.blue);
      var value = false;
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(platform),
          theme: theme,
          home: Scaffold(
            body: DesktopWorkspaceSurface(
              child: Center(
                child: StatefulBuilder(
                  builder: (context, update) => Switch.adaptive(
                    value: value,
                    onChanged: (next) => update(() => value = next),
                  ).compactSwitch(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await check(theme);
    }
  } finally {
    debugDefaultTargetPlatformOverride = null;
  }
}
