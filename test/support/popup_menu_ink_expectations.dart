import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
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

/// 检查 Material 交互高亮实际绘制的位置，保留边框和抗锯齿。
Future<List<int>> sampleMenuPixels(
  WidgetTester tester,
  Finder canvas,
  List<Offset> points,
) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(canvas);
  return (await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      return [
        for (final point in points.map(boundary.globalToLocal))
          bytes.getUint32(
            (point.dy.floor() * image.width + point.dx.floor()) * 4,
          ),
      ];
    } finally {
      image.dispose();
    }
  }))!;
}

/// 从真实外框两侧触发交互，采样 Hover 与按压像素，并比较弹层和外框的左右边缘。
Future<void> expectDropdownTriggerInk(
  WidgetTester tester, {
  required Finder selector,
  required Finder frame,
  required Finder menuSurface,
}) async {
  final bounds = tester.getRect(frame);
  final ink = find.descendant(of: selector, matching: find.byType(InkWell));
  expect(tester.getRect(ink), bounds);
  // Tab 内部的重绘层可能只有文字，取外层画布才能同时采样 Material 上的水波纹。
  final canvas = find
      .ancestor(of: frame, matching: find.byType(RepaintBoundary))
      .last;
  final edges = [
    bounds.centerLeft + const Offset(2, 0),
    bounds.centerRight - const Offset(2, 0),
  ];
  final idle = await sampleMenuPixels(tester, canvas, edges);
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  try {
    await mouse.moveTo(edges.first);
    await tester.pumpAndSettle();
    final hovered = await sampleMenuPixels(tester, canvas, edges);
    for (var i = 0; i < edges.length; i++) {
      expect(hovered[i], isNot(idle[i]));
    }
  } finally {
    await mouse.removePointer();
    await tester.pumpAndSettle();
  }
  for (final (i, edge) in edges.indexed) {
    final press = await tester.startGesture(edge);
    await tester.pump(kPressTimeout);
    await tester.pump(const Duration(milliseconds: 350));
    final pressed = await sampleMenuPixels(tester, canvas, [edge]);
    expect(pressed.single, isNot(idle[i]));
    await press.up();
    await tester.pumpAndSettle();
    final menu = tester.getRect(menuSurface);
    expect(menu.left, closeTo(bounds.left, 0.01));
    expect(menu.right, closeTo(bounds.right, 0.01));
    await tester.tapAt(const Offset(1, 1));
    await tester.pumpAndSettle();
  }
}
