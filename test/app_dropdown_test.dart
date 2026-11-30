import 'package:any_deck/app/theme/app_theme.dart';
import 'package:any_deck/app/widget/app_dropdown.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/popup_menu_ink_expectations.dart';

const _canvas = Key('dropdownCanvas');
const _options = [
  DropdownMenuItem<String?>(value: null, child: Text('全部')),
  DropdownMenuItem<String?>(value: 'middle', child: Text('中间项')),
  DropdownMenuItem<String?>(value: 'a', child: Text('已选项')),
  DropdownMenuItem<String?>(value: 'b', enabled: false, child: Text('禁用项')),
  DropdownMenuItem<String?>(value: 'c', child: Text('末项')),
];

/// 使用弹出路由的真实像素验证边角，同时保留空值选项与取消操作的区别。
void main() {
  for (final form in [false, true]) {
    final type = form ? '表单' : '普通';
    Future<void> open(
      WidgetTester tester,
      ValueChanged<String?> onChanged,
    ) async {
      await tester.pumpWidget(
        RepaintBoundary(
          key: _canvas,
          child: MaterialApp(
            theme: buildAppTheme(Brightness.light),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 220,
                  child: form
                      ? AppDropdownFormField<String?>(
                          initialValue: 'a',
                          items: _options,
                          onChanged: onChanged,
                        )
                      : AppDropdownButton<String?>(
                          value: 'a',
                          items: _options,
                          onChanged: onChanged,
                        ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('已选项'));
      await tester.pumpAndSettle();
    }

    testWidgets('$type下拉菜单的悬停与按压符合首尾圆角', (tester) async {
      await open(tester, (_) {});
      final canvas = find.byKey(_canvas);
      final menu = tester.getRect(find.byType(ListView));
      Rect row(String label) => tester.getRect(
        find
            .ancestor(of: find.text(label).last, matching: find.byType(InkWell))
            .first,
      );
      final first = row('全部');
      final middle = row('中间项');
      final last = row('末项');
      final points = [
        menu.topLeft + const Offset(1, 1),
        menu.topCenter + const Offset(0, 2),
        Offset(menu.left + 2, first.bottom - 2),
        Offset(menu.left + 2, first.bottom + 2),
        menu.bottomCenter - const Offset(0, 2),
        menu.bottomRight - const Offset(1, 1),
        middle.bottomRight - const Offset(2, 2),
        last.topLeft + const Offset(2, 2),
      ];
      final idle = await sampleMenuPixels(tester, canvas, points);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(1, 1));
      addTearDown(mouse.removePointer);
      await mouse.moveTo(first.center);
      await tester.pumpAndSettle();
      final hover = await sampleMenuPixels(tester, canvas, points);
      expect(hover[0], idle[0]);
      expect(hover[1], isNot(idle[1]));
      expect(hover[2], isNot(idle[2]));
      expect(hover[3], idle[3]);

      await mouse.moveTo(middle.center);
      await tester.pumpAndSettle();
      final middleHover = await sampleMenuPixels(tester, canvas, points);
      expect(middleHover[3], isNot(idle[3]));
      expect(middleHover[6], isNot(idle[6]));

      final touch = await tester.startGesture(last.center);
      try {
        // 可滚动列表先等点击手势成立，再推进水波纹动画。
        await tester.pump(kPressTimeout);
        await tester.pump(const Duration(milliseconds: 300));
        final pressed = await sampleMenuPixels(tester, canvas, points);
        expect(pressed[4], isNot(idle[4]));
        expect(pressed[5], idle[5]);
        expect(pressed[7], isNot(idle[7]));
      } finally {
        await touch.cancel();
      }
    });

    testWidgets('$type下拉菜单区分禁用项、Escape 取消和选择空值', (tester) async {
      final selected = <String?>[];
      await open(tester, selected.add);
      await tester.tap(find.text('禁用项').last);
      await tester.pumpAndSettle();
      expect(find.byType(ListView), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(ListView), findsNothing);
      expect(selected, isEmpty);

      await tester.tap(find.text('已选项'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('全部').last);
      await tester.pumpAndSettle();
      expect(selected, <String?>[null]);
      expect(find.byType(ListView), findsNothing);
    });
  }
}
