import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'service_providers.dart';

/// 当前窗口已保存、等待用户关闭提示的录屏文件。页面或菜单销毁不影响结果。
final savedRecordingsProvider = NotifierProvider<SavedRecordings, List<String>>(
  SavedRecordings.new,
);

/// 保存待展示的本地路径，向系统启动器转交窗口内选中的文件操作。
class SavedRecordings extends Notifier<List<String>> {
  @override
  List<String> build() => const [];

  /// 由各录制后端在文件完成写入后调用。相同路径在窗口中只出现一次。
  void add(String path) {
    if (!ref.mounted || path.isEmpty) return;
    final absolute = File(path).absolute.path;
    if (!state.contains(absolute)) state = [absolute, ...state];
  }

  void dismiss(String path) {
    state = [
      for (final saved in state)
        if (saved != path) saved,
    ];
  }

  /// 打开通知绑定的文件或其父目录，即使之后修改了保存设置也可到达原位置。
  Future<bool> open(String path, {required bool folder}) async {
    final host = ref.read(hostPlatformServiceProvider);
    try {
      return folder
          ? await host.openDirectory(File(path).parent.path)
          : await host.openFile(path);
    } catch (_) {
      return false;
    }
  }
}
