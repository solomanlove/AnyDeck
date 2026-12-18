// Windows 忽略外部 unzip，使用同目录的安装包解析器只读取目标图标。
import 'dart:convert';
import 'dart:io';

import '../apk/local_apk_service.dart';
import '../harmony/hdc_service.dart';
import '../process/bounded_process.dart';

/// 设备返回的路径后续用于 HDC shell，仅接受常规的绝对安装路径。
bool validHarmonyInstallPath(String path) =>
    path.startsWith('/') &&
    !path.split('/').contains('..') &&
    RegExp(r'^/[a-zA-Z0-9_./+@=-]+$').hasMatch(path);

Future<String?> readWindowsHapIcon(
  HdcService hdc,
  String device,
  String path,
  File target,
) async {
  if (!validHarmonyInstallPath(path) || !path.endsWith('.hap')) return null;
  final size = await hdc.shell(
    device,
    "stat -c %s '$path'",
    timeout: const Duration(seconds: 5),
  );
  final bytes = int.tryParse(size.stdout.trim()) ?? 0;
  if (!size.isSuccess || bytes <= 0 || bytes > 64 * 1024 * 1024) return null;
  final dir = await Directory.systemTemp.createTemp('anydeck-hap-');
  try {
    final hap = File('${dir.path}/input.hap');
    final transfer = await hdc.fileRecv(
      device,
      path,
      hap.path,
      timeout: const Duration(seconds: 30),
    );
    if (!transfer.isSuccess || await hap.length() != bytes) return null;
    final decoded = await runBoundedProcess(
      LocalApkService().executable,
      ['--hap-icon', hap.path],
      maxOutputBytes: 6 * 1024 * 1024,
      timeout: const Duration(seconds: 10),
    );
    if (decoded.exitCode != 0) return null;
    final json = jsonDecode(decoded.stdout as String) as Map<String, dynamic>;
    final icon = base64Decode(json['icon'] as String);
    if (icon.isEmpty || icon.length > 4 * 1024 * 1024) return null;
    await target.writeAsBytes(icon);
    return target.path;
  } finally {
    await dir.delete(recursive: true);
  }
}
