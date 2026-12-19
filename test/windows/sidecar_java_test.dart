// 模拟 Windows Java 版本输出，不拉起桥接进程和 HDC。
import 'dart:io';

import 'package:any_deck/app/window/mirror/model/mirror_error_info.dart';
import 'package:any_deck/core/harmony/windows_sidecar_java.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Windows 跳过 Java 17，保留安装路径中的空格和中文', () async {
    final paths = <String>[];
    final java = await resolveWindowsSidecarJava(
      environment: {'JAVA_HOME': r'C:\old', 'PATH': r'"D:\开发 工具\bin";E:\other'},
      probe: (path) async {
        paths.add(path);
        final major = paths.length == 1 ? 17 : 21;
        return ProcessResult(1, 0, '', 'openjdk version "$major.0.1"');
      },
    );
    expect(java, r'D:\开发 工具\bin\java.exe');
    expect(paths, [r'C:\old\bin\java.exe', java]);
  });

  test('找不到兼容 Java 时保留可翻译的依赖提示', () async {
    try {
      await resolveWindowsSidecarJava(
        environment: {'PATH': r'C:\bin'},
        probe: (path) async => ProcessResult(1, 0, '', 'java version "1.8.0"'),
      );
      fail('不可接受 Java 8');
    } on StateError catch (error) {
      expect(
        MirrorErrorInfo.fromRawError(error.toString()).descriptionKey,
        'harmonyMirrorJavaRequired',
      );
    }
  });
}
