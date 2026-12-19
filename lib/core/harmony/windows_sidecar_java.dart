// Windows 仅在启动鸿蒙投屏时选择 Java。随包 Main.class 的 class major 为 65。
import 'dart:async';
import 'dart:io';

import '../process/bounded_process.dart';

/// 按配置、IDE 附带运行时和 PATH 依次检查，不用 shell 拼接带空格的路径。
Future<String> resolveWindowsSidecarJava({
  Map<String, String>? environment,
  Future<ProcessResult> Function(String executable)? probe,
}) async {
  final env = environment ?? Platform.environment;
  final candidates = <String>{
    for (final key in ['JAVA_HOME', 'JAVA_HOME_21_X64', 'JDK_HOME'])
      if (env[key] case final home? when home.isNotEmpty)
        '$home\\bin\\java.exe',
    if (env['ProgramFiles'] case final root? when root.isNotEmpty) ...[
      '$root\\Huawei\\DevEco Studio\\jbr\\bin\\java.exe',
      '$root\\Android\\Android Studio\\jbr\\bin\\java.exe',
    ],
    for (final dir in (env['PATH'] ?? '').split(';'))
      if (dir.trim().isNotEmpty) '${dir.trim().replaceAll('"', '')}\\java.exe',
  };
  final elapsed = Stopwatch()..start();
  for (final candidate in candidates) {
    if (probe == null && !await File(candidate).exists()) continue;
    final remaining = const Duration(seconds: 6) - elapsed.elapsed;
    if (remaining <= Duration.zero) break;
    try {
      final result =
          await (probe?.call(candidate) ??
              runBoundedProcess(
                candidate,
                ['-version'],
                timeout: remaining < const Duration(seconds: 2)
                    ? remaining
                    : const Duration(seconds: 2),
              ));
      if (result.exitCode != 0) continue;
      final output = '${result.stderr}\n${result.stdout}';
      final version = RegExp(r'(?:openjdk|java) version "(\d+)')
          .firstMatch(output);
      if ((int.tryParse(version?.group(1) ?? '') ?? 0) >= 21) return candidate;
    } on ProcessException {
      continue;
    } on TimeoutException {
      continue;
    }
  }
  throw StateError('harmonyMirrorJavaRequired');
}
