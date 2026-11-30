import 'dart:convert';
import 'dart:io';

import 'share_batch_contract.dart';
import 'share_batch_sessions.dart';
import 'share_core_sessions.dart';
import 'share_local_name.dart';
import 'share_local_instance.dart';
import 'share_transfer_protocol.dart';

/// 通用批次 IPC 调用边界；probe/launch 可注入离线进程测试，失败时回收已启动进程。
class ShareBatchClient {
  const ShareBatchClient({required this.probe, required this.launch, this.coreExecutable});
  /// 校验通用批次契约，返回已安装 Core 支持的小米互传方向。
  final Future<XiaomiShareSupport> Function() probe;
  final Future<Process> Function() launch;
  final String? coreExecutable;

  Future<ShareBatchTransfer> send({
    required ShareBatchRequest request,
    required InternetAddress local,
    required InternetAddress peer,
    required int port,
    ShareTransferProtocol protocol = ShareTransferProtocol.huawei,
  }) async {
    final value = request.request(
      localIp: local.address,
      peerIp: peer.address,
      port: port,
      protocol: protocol,
    );
    final xiaomiSupport = await probe();
    if (protocol == ShareTransferProtocol.xiaomi && xiaomiSupport != XiaomiShareSupport.bidirectional) {
      throw const FormatException('Share Core Xiaomi unavailable');
    }
    final process = await launch();
    try {
      final session = ShareBatchTransfer(process, request, coreExecutable: coreExecutable);
      process.stdin.writeln(jsonEncode(value));
      await process.stdin.flush();
      await process.stdin.close();
      return session;
    } catch (_) {
      await stopShareCoreProcess(process, coreExecutable: coreExecutable);
      rethrow;
    }
  }

  Future<ShareBatchReceiveSession> receive({
    required InternetAddress local,
    required InternetAddress broadcast,
    required Directory output,
    String localName = ShareLocalName.defaultName,
    bool directMode = false,
  }) async {
    ShareLocalName.validate(localName);
    if (local.type != InternetAddressType.IPv4 ||
        broadcast.type != InternetAddressType.IPv4 ||
        !output.isAbsolute ||
        await FileSystemEntity.type(output.path, followLinks: false) !=
            FileSystemEntityType.notFound ||
        !await output.parent.exists()) {
      throw const FormatException(
        'Invalid batch receive destination or address',
      );
    }
    final xiaomiSupport = await probe();
    final value = {
      'version': ShareBatchContract.version,
      'command': 'receive_batch_interactive',
      if (xiaomiSupport != XiaomiShareSupport.unavailable) 'local_instance_id': ShareLocalInstance.id,
      'local_name': localName,
      'local_ip': local.address,
      'broadcast_ip': broadcast.address,
      'output_dir': output.path,
      'duration_seconds': 120,
      'direct_mode': directMode,
    };
    if (utf8.encode(jsonEncode(value)).length > 65536) {
      throw const FormatException('Batch request too large');
    }
    final process = await launch();
    final session = ShareBatchReceiveSession(process, directory: output.path,
        xiaomiSupport: xiaomiSupport, coreExecutable: coreExecutable);
    try {
      process.stdin.writeln(jsonEncode(value));
      await process.stdin.flush();
      return session;
    } catch (_) {
      await session.stop();
      rethrow;
    }
  }
}
