/// 设备管理与模拟器侧栏共用 HDC 系统属性中的模拟器标记。
abstract final class HarmonyEmulatorIdentity {
  /// 一次读取 HVD 名称和产品属性，兼容未提供 HVD 名称的镜像。
  static const probeCommand =
      r"param get | grep -E '^[[:space:]]*(ohos\.qemu\.hvd\.name|"
      r"const\.product\.(model|name|marketing_name|software\.version))[[:space:]]*='";

  static final _parameter = RegExp(
    r'^[ \t]*([\w.]+)[ \t]*=[ \t]*([^\r\n]*)',
    multiLine: true,
  );
  static final _emulatorBuild = RegExp(
    r'(?:^|\()emulator[ \t]+\d+\.',
    caseSensitive: false,
  );

  /// 仅匹配 HDC 上报的完整型号或产品名。
  static bool matchesModel(String? model) =>
      model?.trim().toLowerCase() == 'emulator';

  /// 软件版本可以是原始 HDC 值，也可以是概览缓存中括号内的构建信息。
  static bool matchesBuild(String? version) =>
      _emulatorBuild.hasMatch(version?.trim() ?? '');

  static bool matchesParameters(String output) {
    return _parameter.allMatches(output).any((match) {
      final value = match[2]!.trim();
      return switch (match[1]) {
        'ohos.qemu.hvd.name' => value.isNotEmpty,
        'const.product.software.version' => matchesBuild(value),
        'const.product.model' ||
        'const.product.name' ||
        'const.product.marketing_name' => matchesModel(value),
        _ => false,
      };
    });
  }
}
