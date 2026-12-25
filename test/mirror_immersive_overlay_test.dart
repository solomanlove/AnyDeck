import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:any_deck/app/theme/app_theme_sizes.dart';
import 'package:any_deck/app/window/mirror/mirror_immersive_overlay.dart';

void main() {
  testWidgets('隐藏控制栏时画面四角一致，恢复时取消圆角且尺寸不变', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MirrorImmersiveOverlay(
          viewer: SizedBox.expand(key: Key('viewer')),
          titleBar: SizedBox.expand(),
          toolbar: SizedBox.expand(),
        ),
      ),
    );
    final viewer = find.byKey(const Key('viewer'));
    final clip = find.ancestor(of: viewer, matching: find.byType(ClipRRect));
    final originalSize = tester.getSize(viewer);
    expect(tester.widget<ClipRRect>(clip).borderRadius, BorderRadius.zero);

    await tester.pump(const Duration(milliseconds: 1500));
    expect(tester.widget<ClipRRect>(clip).borderRadius, AppThemeSizes.radiusLarge);
    expect(tester.getSize(viewer), originalSize);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(10, 10));
    await tester.pump();
    expect(tester.widget<ClipRRect>(clip).borderRadius, BorderRadius.zero);
    expect(tester.getSize(viewer), originalSize);
    await mouse.removePointer();
  });
}
