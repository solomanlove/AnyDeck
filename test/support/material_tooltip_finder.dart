import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 包含可见文字的提示会关闭重复的语义朗读，直接按 Material Tooltip 的消息定位。
Finder materialTooltip(String message) => find.byWidgetPredicate(
  (widget) => widget is Tooltip && widget.message == message,
  description: 'Tooltip «$message»',
);
