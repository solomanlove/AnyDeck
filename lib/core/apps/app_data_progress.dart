/// 单次应用数据备份或恢复的实际执行阶段，切换策略时重新计数。
enum AppDataStage {
  checking,
  legacy,
  backupStream,
  restoreStream,
  rootArchive,
  rootDownload,
  rootUpload,
  rootExtract,
  finishing,
}

/// 只描述当前阶段的传输量，无法取得归档总大小时不估算百分比。
class AppDataProgress {
  const AppDataProgress(
    this.stage, {
    this.transferredBytes = 0,
    this.totalBytes,
  });

  final AppDataStage stage;
  final int transferredBytes;
  final int? totalBytes;

  /// 数据写完后还要等待命令退出，收尾阶段不提前显示任务成功。
  double? get fraction {
    final total = totalBytes;
    if (total == null || total <= 0 || stage == AppDataStage.finishing) {
      return null;
    }
    return (transferredBytes / total).clamp(0, 1);
  }
}

typedef AppDataProgressCallback = void Function(AppDataProgress progress);
