import '../adb/adb_result.dart';
import 'hdc_service.dart';

/// HDC 服务端生命周期管理扩展
extension HdcServiceServerExtension on HdcService {
  /// 终止并重新启动 HDC 服务端。
  Future<AdbResult> restartServer() async {
    final killResult = await run(['kill', '-r']);
    if (killResult.isSuccess ||
        killResult.exitCode == 124 ||
        killResult.exitCode == 127) {
      return killResult;
    }
    // 兼容不支持 kill -r 的版本。停止失败时不能把仍在运行的旧服务报为重启成功。
    final stopped = await run(['kill']);
    if (!stopped.isSuccess) return stopped;
    return run(['start']);
  }
}
