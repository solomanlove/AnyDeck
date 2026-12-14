import 'dart:async';
import 'dart:io';

import 'package:any_deck/core/files/file_manager_service.dart';
import 'package:any_deck/core/files/remote_file.dart';
import 'package:any_deck/core/process/host_platform_service.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/features/files/controller/file_preview_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/controlled_process.dart';

/// 只创建本次测试的临时预览文件，不连接设备或打开系统应用。
class _PreviewFiles extends Fake implements FileManagerService {
  int pulls = 0;

  @override
  Future<Process> startPull(
    String deviceId,
    String remotePath,
    String localPath,
  ) async {
    pulls++;
    final localFile = await File(localPath).writeAsString('preview');
    addTearDown(() async {
      if (await localFile.exists()) await localFile.delete();
    });
    return ControlledProcess()..finish();
  }
}

/// 控制宿主机打开文件的完成时间，观察传输状态和取消结果。
class _PreviewHost extends Fake implements HostPlatformService {
  final opening = Completer<void>();
  final opened = Completer<bool>();

  @override
  Future<bool> openFile(String filePath) {
    if (!opening.isCompleted) opening.complete();
    return opened.future;
  }
}

void main() {
  test('传输完成即结束加载，取消打开后保留完整缓存', () async {
    final files = _PreviewFiles();
    final host = _PreviewHost();
    final container = ProviderContainer(
      overrides: [
        fileManagerServiceProvider.overrideWithValue(files),
        hostPlatformServiceProvider.overrideWithValue(host),
      ],
    );
    addTearDown(container.dispose);
    final controller = container.read(filePreviewControllerProvider.notifier);
    final file = RemoteFile(
      name: 'preview-${DateTime.now().microsecondsSinceEpoch}.txt',
      type: RemoteFileType.file,
    );
    Future<FilePreviewResult> preview() => controller.preview(
      deviceId: 'test',
      remotePath: '/${file.name}',
      file: file,
    );

    final pending = preview();
    expect(container.read(filePreviewControllerProvider).isLoading, isTrue);
    await host.opening.future;
    expect(container.read(filePreviewControllerProvider).isLoading, isFalse);
    controller.cancel();
    host.opened.complete(true);
    expect((await pending).type, FilePreviewResultType.canceled);
    expect((await preview()).type, FilePreviewResultType.opened);
    expect(files.pulls, 1);
  });

  group('FilePreviewController.isPreviewable', () {
    test('支持的扩展名不区分大小写', () {
      const file = RemoteFile(name: 'PHOTO.JPEG', type: RemoteFileType.file);

      expect(FilePreviewController.isPreviewable(file), isTrue);
    });

    test('目录和未知扩展名不进入预览链路', () {
      const folder = RemoteFile(name: 'Pictures', type: RemoteFileType.folder);
      const unknown = RemoteFile(
        name: 'archive.unknown',
        type: RemoteFileType.file,
      );

      expect(FilePreviewController.isPreviewable(folder), isFalse);
      expect(FilePreviewController.isPreviewable(unknown), isFalse);
    });
  });
}
