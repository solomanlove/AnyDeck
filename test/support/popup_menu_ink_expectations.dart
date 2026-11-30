import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 检查真实菜单路由中每一行的墨水区域相接，首尾贴合裁切水波纹的圆角外框。
void expectPopupMenuInkBounds(WidgetTester tester, Finder entries) {
  final surface = find.ancestor(
    of: entries.first,
    matching: find.byType(Material),
  ).first;
  final material = tester.widget<Material>(surface);
  expect(material.clipBehavior, Clip.antiAlias);
  final shape = material.shape! as RoundedRectangleBorder;
  expect(shape.borderRadius, isNot(BorderRadius.zero));

  final menu = tester.getRect(surface);
  var nextTop = menu.top;
  for (final entry in entries.evaluate()) {
    final ink = find.descendant(
      of: find.byElementPredicate((element) => element == entry),
      matching: find.byType(InkWell),
    );
    final row = tester.getRect(ink);
    expect(row.left, closeTo(menu.left, 0.01));
    expect(row.right, closeTo(menu.right, 0.01));
    expect(row.top, closeTo(nextTop, 0.01));
    nextTop = row.bottom;
  }
  expect(nextTop, closeTo(menu.bottom, 0.01));
}
