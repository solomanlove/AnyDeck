import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'share_core_contract.dart';
import 'windows_share_core.dart';
import 'share_batch_contract.dart';
import 'share_batch_client.dart';
import 'share_batch_sessions.dart';
import 'share_core_sessions.dart';
import 'share_local_name.dart';
import 'share_local_instance.dart';
import 'share_transfer_protocol.dart';

export 'share_core_contract.dart';
export 'share_file_progress.dart';
export 'share_core_sessions.dart';
export 'share_batch_contract.dart';
export 'share_batch_sessions.dart';
export 'share_transfer_protocol.dart';

/// 私有 Share Core 的公开 IPC 契约；不包含任何 Huawei Share 协议字段。
class ShareCoreCapabilities {
  const ShareCoreCapabilities({
    required this.discovery,
    required this.send,
    required this.receive,
    required this.coreVersion,
    required this.maxFileBytes,
    this.directMode = false,
    this.honor = false,
    bool xiaomi = false,
    bool xiaomiReceive = false,
  }) : xiaomiSupport = xiaomi ? XiaomiShareSupport.bidirectional
           : xiaomiReceive ? XiaomiShareSupport.receiveOnly : XiaomiShareSupport.unavailable;

  final bool discovery;
  final bool send;
  final bool receive;
  final String coreVersion;
  final int maxFileBytes;
  final bool directMode;
  /// 独立实验能力；不提升生产send/receive声明。
  final bool honor;
  final XiaomiShareSupport xiaomiSupport;
  bool get xiaomi => xiaomiSupport == XiaomiShareSupport.bidirectional;
  bool get xiaomiReceive => xiaomiSupport != XiaomiShareSupport.unavailable;

  /// 仅接受与当前主仓库兼容的握手版本与明确声明的布尔能力。
  static ShareCoreCapabilities parse(String line) {
    final value = jsonDecode(line);
    if (value is! Map<String, dynamic> ||
        value['event'] != 'hello' ||
        value['version'] != ShareCoreContract.version ||
        value['core_version'] is! String) {
      throw const FormatException('Incompatible Share Core handshake');
    }
    final capabilities = value['capabilities'];
    if (capabilities is! Map<String, dynamic> ||
        capabilities['discovery'] is! bool ||
        capabilities['send'] is! bool ||
        capabilities['receive'] is! bool) {
      throw const FormatException('Invalid Share Core capabilities');
    }
    final experimental = value['experimental'];
    if (experimental is! Map<String, dynamic> ||
        experimental['max_file_bytes'] != ShareCoreContract.maxFileBytes ||
        experimental['max_transfer_seconds'] !=
            ShareCoreContract.transferTimeout.inSeconds ||
        experimental['progress'] != true ||
        experimental['graceful_cancel'] != true ||
        experimental['native_batch'] != true ||
        experimental['file_progress'] != true ||
        experimental['batch_local_name'] != true ||
        experimental['max_local_name_bytes'] != ShareLocalName.maxBytes ||
        experimental['max_files'] != ShareBatchContract.maxFiles ||
        experimental['max_batch_bytes'] != ShareBatchContract.maxBytes ||
        (experimental.containsKey('honor') && experimental['honor'] is! bool) ||
        (experimental.containsKey('xiaomi') && experimental['xiaomi'] is! bool) ||
        (experimental.containsKey('xiaomi_receive') && experimental['xiaomi_receive'] is! bool)) {
      throw const FormatException(
        'Incompatible experimental transfer contract',
      );
    }
    return ShareCoreCapabilities(
      discovery: capabilities['discovery'] as bool,
      send: capabilities['send'] as bool,
      receive: capabilities['receive'] as bool,
      coreVersion: value['core_version'] as String,
      maxFileBytes: experimental['max_file_bytes'] as int,
      directMode: experimental['direct_mode'] == true,
      honor: experimental['honor'] == true,
      xiaomi: experimental['xiaomi'] == true,
      xiaomiReceive: experimental['xiaomi_receive'] == true,
    );
  }
}

/// 发现摘要中的设备形态。旧版或未识别的字段保留为 unknown。
enum ShareDeviceKind {
  computer,
  tablet,
  phone,
  unknown;

  static ShareDeviceKind parse(Object? value) =>
      switch (value is String ? value.trim().toLowerCase() : null) {
        'computer' || 'desktop' || 'laptop' || 'pc' => computer,
        'tablet' || 'pad' => tablet,
        'phone' || 'smartphone' => phone,
        _ => unknown,
      };
}

/// 私有核心发现的局域网设备摘要；只暴露界面需要的字段。
class ShareCorePeer {
  const ShareCorePeer({
    required this.address,
    required this.port,
    required this.name,
    this.protocol = ShareTransferProtocol.huawei,
    this.isComputer = false,
    this.brand = '',
    this.kind = ShareDeviceKind.unknown,
  });

  final InternetAddress address;
  final int port;
  final String name;
  final ShareTransferProtocol protocol;

  /// 已确认可跨协议合并的桌面广播，独立于名称推断的展示形态。
  final bool isComputer;
  final String brand;
  final ShareDeviceKind kind;
  String get key => protocol.peerKey(address.address);

  /// 为同机的发送端点保留电脑标记，发现窗口关闭后批次头像仍可沿用。
  ShareCorePeer asComputer(String desktopBrand) => isComputer
      ? this
      : ShareCorePeer(
          address: address,
          port: port,
          name: name,
          protocol: protocol,
          isComputer: true,
          brand: desktopBrand,
          kind: ShareDeviceKind.computer,
        );

  /// 拒绝格式错误或超出端口范围的核心进程输出。
  static ShareCorePeer parse(Map<String, dynamic> value) {
    final address = InternetAddress.tryParse(value['ip']?.toString() ?? '');
    final port = value['port'];
    final name = value['name'];
    final protocol = ShareTransferProtocol.fromMap(value);
    if (value['event'] != 'device' ||
        address == null ||
        address.type != InternetAddressType.IPv4 ||
        port is! int ||
        port < 1 ||
        port > 65535 ||
        (protocol == ShareTransferProtocol.honor && port != 5700) ||
        name is! String ||
        name.length > 256) {
      throw const FormatException('Invalid Share Core peer');
    }
    final brand = value['brand'];
    final kind = ShareDeviceKind.parse(value['device_type']);
    return ShareCorePeer(
      address: address,
      port: port,
      name: name,
      protocol: protocol,
      // 当前 macOS Core 的 Honor 桌面广播使用 Apple，手机广播使用 HONOR。
      isComputer:
          protocol == ShareTransferProtocol.honor &&
          brand == 'Apple' &&
          (kind == ShareDeviceKind.unknown || kind == ShareDeviceKind.computer),
      brand: brand is String ? brand : '',
      kind: kind,
    );
  }
}

/// 启动 App 包内已校验的原生服务；握手失败时显式报错，绝不降级执行外部脚本。
class ShareCoreClient {
  const ShareCoreClient();

  File get _executable {
    final root = File(Platform.resolvedExecutable).parent.path;
    final suffix = Platform.isWindows ? '.exe' : '';
    return File('$root/ShareCore/anydeck-share-core$suffix');
  }

  Future<bool> _bundled() async {
    if (Platform.isWindows) return WindowsShareCore.check(_executable);
    return Platform.isMacOS && await _executable.exists();
  }

  Future<ShareCoreCapabilities> probe() async {
    if (!await _bundled()) {
      throw const FileSystemException('Share Core is not bundled');
    }
    final process = await Process.start(_executable.path, const []);
    try {
      process.stdin.writeln(
        jsonEncode({'version': ShareCoreContract.version, 'command': 'hello'}),
      );
      await process.stdin.flush();
      final line = await process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .first
          .timeout(const Duration(seconds: 5));
      return ShareCoreCapabilities.parse(line);
    } finally {
      process.kill();
      await process.exitCode.timeout(
        const Duration(seconds: 2),
        onTimeout: () {
          process.kill(ProcessSignal.sigkill);
          return -1;
        },
      );
    }
  }

  /// 按指定网卡地址发现设备；关闭订阅会终止独立原生进程。
  Stream<ShareCorePeer> discover({
    required InternetAddress localAddress,
    required InternetAddress broadcastAddress,
    required Duration duration,
    String localName = ShareLocalName.defaultName,
  }) async* {
    ShareLocalName.validate(localName);
    if (!await _bundled()) {
      throw const FileSystemException('Share Core is not bundled');
    }
    if (localAddress.type != InternetAddressType.IPv4 ||
        broadcastAddress.type != InternetAddressType.IPv4 ||
        duration.inSeconds < 1 ||
        duration.inSeconds > 120) {
      throw const FormatException('Invalid Share Core discovery request');
    }
    final capabilities = await probe();
    final process = await Process.start(_executable.path, const []);
    try {
      process.stdin.writeln(
        jsonEncode({
          'version': ShareCoreContract.version,
          'command': 'discover',
          if (capabilities.xiaomiReceive) 'local_instance_id': ShareLocalInstance.id,
          'local_name': localName,
          'local_ip': localAddress.address,
          'broadcast_ip': broadcastAddress.address,
          'duration_seconds': duration.inSeconds,
        }),
      );
      await process.stdin.flush();
      await for (final line
          in process.stdout
              .transform(utf8.decoder)
              .transform(const LineSplitter())
              .timeout(duration + const Duration(seconds: 5))) {
        final value = jsonDecode(line);
        if (value is! Map<String, dynamic>) {
          throw const FormatException('Invalid Share Core response');
        }
        switch (value['event']) {
          case 'device':
            final peer = ShareCorePeer.parse(value);
            if (peer.protocol != ShareTransferProtocol.xiaomi || capabilities.xiaomi) {
              yield peer;
            }
            break;
          case 'discovery_finished':
            return;
          case 'error':
            throw StateError(
              'Share Core ${value['code']}: ${value['reason'] ?? 'discovery_failed'}',
            );
          default:
            throw const FormatException('Unexpected Share Core response');
        }
      }
      throw const FormatException('Share Core closed discovery unexpectedly');
    } finally {
      process.kill();
      await process.exitCode.timeout(
        const Duration(seconds: 2),
        onTimeout: () {
          process.kill(ProcessSignal.sigkill);
          return -1;
        },
      );
    }
  }

  /// 测试入口传输一个普通非空文件；私有核心仍要求显式环境开关。
  Future<ShareCoreTransfer> sendFileForTest({
    required InternetAddress localAddress,
    required ShareCorePeer peer,
    required File file,
  }) async {
    if (peer.protocol != ShareTransferProtocol.huawei) {
      throw const FormatException('Share Core native batch required');
    }
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file ||
        stat.size < 1 ||
        stat.size > ShareCoreContract.maxFileBytes) {
      throw const FormatException('Select one nonempty regular file');
    }
    return _startTransfer({
      'command': 'send_file_experimental',
      'peer_ip': peer.address.address,
      'port': peer.port,
      'local_ip': localAddress.address,
      'path': file.path,
    }, expectedEvent: 'file_sent');
  }

  /// 目录必须尚不存在，由私有核心以受限权限创建，避免覆盖用户文件。
  Future<ShareCoreTransfer> receiveFileForTest({
    required InternetAddress localAddress,
    required InternetAddress broadcastAddress,
    required InternetAddress peerAddress,
    required Directory outputDirectory,
  }) async {
    if (await outputDirectory.exists() ||
        !await outputDirectory.parent.exists()) {
      throw const FormatException('Receive folder must be new');
    }
    return _startTransfer({
      'command': 'receive_file_experimental',
      'peer_ip': peerAddress.address,
      'local_ip': localAddress.address,
      'broadcast_ip': broadcastAddress.address,
      'output_dir': outputDirectory.path,
    }, expectedEvent: 'file_received');
  }

  /// 启动不绑定特定手机的接收窗口；所有认证与传输逻辑由私有核心完成。
  Future<ShareCoreReceiveSession> startInteractiveReceiver({
    required InternetAddress localAddress,
    required InternetAddress broadcastAddress,
    required Directory outputDirectory,
  }) async {
    if (!await _bundled()) {
      throw const FileSystemException('Share Core is not bundled');
    }
    if (await outputDirectory.exists() ||
        !await outputDirectory.parent.exists()) {
      throw const FormatException('Receive folder must be new');
    }
    await probe();
    final process = await Process.start(
      _executable.path,
      const [],
      environment: const {'ANYDECK_SHARE_EXPERIMENTAL': '1'},
    );
    final session = ShareCoreReceiveSession(process, coreExecutable: _executable.path);
    process.stdin.writeln(
      jsonEncode({
        'version': ShareCoreContract.version,
        'command': 'receive_file_interactive',
        'local_ip': localAddress.address,
        'broadcast_ip': broadcastAddress.address,
        'output_dir': outputDirectory.path,
        'duration_seconds': 120,
      }),
    );
    await process.stdin.flush();
    return session;
  }

  /// 原生批次发送入口；声明大小已由 UI 确认，核心启动网络前再逐项核对。
  Future<ShareBatchTransfer> sendBatchForTest({required InternetAddress localAddress,
    required ShareCorePeer peer, required ShareBatchRequest request}) =>
      _batchClient(protocol: peer.protocol).send(request: request, local: localAddress, peer: peer.address, port: peer.port,
        protocol: peer.protocol);

  /// 手动授权的直连接收入口；LAN入口保持默认关闭直连，避免隐式切换网络。
  Future<ShareCoreReceiveSession> startDirectBatchReceiver({
    required InternetAddress localAddress,
    required InternetAddress broadcastAddress,
    required Directory outputDirectory,
    String localName = ShareLocalName.defaultName,
  }) async {
    final capabilities = await probe();
    if (!capabilities.directMode) {
      throw const FormatException('Share Core direct mode unavailable');
    }
    return _batchClient().receive(local: localAddress, broadcast: broadcastAddress,
      output: outputDirectory, localName: localName, directMode: true);
  }

  /// 原生批次来件必须明确确认，文件与最终摘要齐全后才通知服务完成。
  Future<ShareCoreReceiveSession> startBatchReceiver({required InternetAddress localAddress,
    required InternetAddress broadcastAddress, required Directory outputDirectory,
    String localName = ShareLocalName.defaultName}) =>
      _batchClient().receive(local: localAddress, broadcast: broadcastAddress, output: outputDirectory, localName: localName);

  ShareBatchClient _batchClient({ShareTransferProtocol protocol = ShareTransferProtocol.huawei}) => ShareBatchClient(
    coreExecutable: _executable.path,
    probe: () async {
      if (ShareCoreContract.version != ShareBatchContract.version) throw StateError('Batch contract not active');
      final capabilities = await probe();
      if (protocol == ShareTransferProtocol.honor && !capabilities.honor) {
        throw const FormatException('Share Core Honor unavailable');
      }
      return capabilities.xiaomiSupport;
    },
    launch: () => Process.start(_executable.path, const [],
      environment: const {'ANYDECK_SHARE_EXPERIMENTAL': '1'}),
  );

  Future<ShareCoreTransfer> _startTransfer(
    Map<String, Object> request, {
    required String expectedEvent,
  }) async {
    if (!await _bundled()) {
      throw const FileSystemException('Share Core is not bundled');
    }
    await probe();
    final process = await Process.start(
      _executable.path,
      const [],
      environment: const {'ANYDECK_SHARE_EXPERIMENTAL': '1'},
    );
    try {
      final transfer = ShareCoreTransfer(process, expectedEvent, coreExecutable: _executable.path);
      process.stdin.writeln(
        jsonEncode({
          'version': ShareCoreContract.version,
          ...request,
          'duration_seconds': expectedEvent == 'file_sent'
              ? ShareCoreContract.transferTimeout.inSeconds
              : 120,
        }),
      );
      await process.stdin.flush();
      await process.stdin.close();
      return transfer;
    } catch (_) {
      await stopShareCoreProcess(process, coreExecutable: _executable.path);
      rethrow;
    }
  }
}
