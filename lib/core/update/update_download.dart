import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'anydeck_release.dart';
import 'update_download_store.dart';

/// 更新包应跨应用退出保留。目录归属于当前用户的 AnyDeck。
Future<UpdateDownloadStore> _store() async {
  final support = await getApplicationSupportDirectory();
  return UpdateDownloadStore(Directory('${support.path}/updates'));
}

Future<bool> hasPendingUpdate(UpdateArchive asset) async =>
    (await _store()).hasPending(asset);

Future<File> downloadUpdate(
  UpdateArchive asset,
  void Function(int) progress,
) async => (await _store()).download(asset, progress);

/// 安装交接后只回收本次下载文件及空目录，不递归删除外部内容。
Future<void> discardUpdate(File archive) async {
  if (await archive.exists()) await archive.delete();
  if (await archive.parent.exists()) await archive.parent.delete();
}
