import 'dart:io';
import 'dart:ui';
import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';
import 'package:glassmorphism/glassmorphism.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/app_theme.dart';
import '../../../core/logging/log_service.dart';
import '../../../core/logging/app_log_recorder.dart';
import '../../widget/local_log_capture_button.dart';
import 'console_toolbar_button.dart';
import 'console_embedded_toolbar.dart';

/// 将 ISO 8601 时间转换为控制台使用的可读格式，不改变底层日志内容。
String formatConsoleTimestamp(String timestamp) =>
    timestamp.replaceFirst('T', ' ');

/// 主窗口底部面板和独立控制台共用的日志视图。
class ConsoleWindowPanel extends ConsumerStatefulWidget {
  /// [isEmbedded] 使用紧凑 Toolbar；[onPopOut] 和 [onClose] 由宿主处理窗口与面板。
  const ConsoleWindowPanel({
    super.key,
    this.isEmbedded = false,
    this.onPopOut,
    this.onClose,
  });

  final bool isEmbedded;
  final VoidCallback? onPopOut;
  final VoidCallback? onClose;

  @override
  ConsumerState<ConsoleWindowPanel> createState() => _ConsoleWindowPanelState();
}

class _ConsoleWindowPanelState extends ConsumerState<ConsoleWindowPanel> {
  /// 匹配 HDC 设备发现的详细列表和兼容回退命令。
  static final _hdcDiscoveryLog = RegExp(
    r'^\S+\s+[VDI]\s+(?:\[\S+\]\s+)?hdc: hdc list targets(?: -v)?$',
  );

  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();

  /// 是否自动滚动到最底部
  bool _autoScroll = true;

  /// 是否隐藏心跳/周期性轮询命令
  bool _hideHeartbeats = true;

  /// 当前搜索关键字
  String _searchQuery = '';

  /// 聚焦警告和错误；与关键词筛选共同生效。
  bool _keyLogsOnly = false;

  @override
  void initState() {
    super.initState();
    // 启动时同步主 Isolate 已记录的历史日志
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(logHistoryProvider.notifier).syncHistory();
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  /// 过滤命令是否是心跳/周期性轮询（例如 devices -l，dumpsys cpuinfo，top，ps等）
  bool _isHeartbeat(String line) {
    final l = line.toLowerCase();
    return l.contains('devices -l') ||
        l.contains('dumpsys cpuinfo') ||
        l.contains('dumpsys meminfo') ||
        l.contains('top -b -n 1') ||
        l.contains('ps -ef') ||
        l.contains('ps -w') ||
        l.contains('getprop sys.power') ||
        l.contains('screencap -p') ||
        _hdcDiscoveryLog.hasMatch(line);
  }

  /// 复制当前过滤后的全部日志到剪贴板
  void _copyAllLogs(List<String> filteredLogs) {
    final text = filteredLogs.join('\n');
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.l10n.t('copySuccess')),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  /// 构建带语法高亮的单条日志 TextSpan
  TextSpan _buildLogSpan(String line, ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    // 支持带日期的运行记录与旧版时间格式，异常堆栈保留为同一条日志。
    final match = RegExp(r'^(\S+)\s+([VDIWEF])\s+([\s\S]*)$').firstMatch(line);
    final TextStyle defaultStyle = TextStyle(
      fontFamily: Platform.isMacOS ? 'Menlo' : 'Consolas',
      fontSize: 12.0,
      height: 1.4,
      color: theme.colorScheme.onSurface,
    );

    if (match == null) {
      return TextSpan(text: '$line\n', style: defaultStyle);
    }

    final time = formatConsoleTimestamp(match.group(1)!);
    final level = match.group(2)!;
    final content = match.group(3)!;

    final Color levelColor = switch (level) {
      'E' || 'F' => const Color(0xfff44336), // 红色错误
      'W' => const Color(0xffffb300), // 橙色警告
      _ => isDark ? const Color(0xff00e676) : const Color(0xff2e7d32), // 绿色信息
    };

    return TextSpan(
      style: defaultStyle,
      children: [
        TextSpan(
          text: '$time ',
          style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
        ),
        TextSpan(
          text: '$level ',
          style: TextStyle(color: levelColor, fontWeight: FontWeight.bold),
        ),
        TextSpan(text: '$content\n'),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final logs = ref.watch(logHistoryProvider);

    // 过滤日志
    final filteredLogs = logs.where((log) {
      final isKey = AppLogRecorder.isKeyLog(log);
      if (_keyLogsOnly && !isKey) return false;
      if (_hideHeartbeats && !isKey && _isHeartbeat(log)) {
        return false;
      }
      if (_searchQuery.isNotEmpty) {
        return log.toLowerCase().contains(_searchQuery);
      }
      return true;
    }).toList();

    // 当日志增加时，如果开启了自动滚动，则滑动到最底下
    ref.listen<List<String>>(logHistoryProvider, (prev, next) {
      if (_autoScroll && _scrollController.hasClients) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scrollController.hasClients) {
            _scrollController.animateTo(
              _scrollController.position.maxScrollExtent,
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
            );
          }
        });
      }
    });

    // 磨砂玻璃色调配置
    final glassBgColor = theme.appColors.glassSurface;
    final terminalBgColor = theme.appColors.sunkenSurface;

    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
      child: Container(
        color: glassBgColor,
        child: Column(
          children: [
            if (widget.isEmbedded)
              ConsoleEmbeddedToolbar(
                searchController: _searchController,
                onSearchChanged: (value) => setState(
                  () => _searchQuery = value.trim().toLowerCase(),
                ),
                keyLogsOnly: _keyLogsOnly,
                onToggleKeyLogs: () => setState(() => _keyLogsOnly = !_keyLogsOnly),
                hideHeartbeats: _hideHeartbeats,
                onToggleHeartbeats: () => setState(() => _hideHeartbeats = !_hideHeartbeats),
                autoScroll: _autoScroll,
                onToggleAutoScroll: () => setState(() => _autoScroll = !_autoScroll),
                onCopy: () => _copyAllLogs(filteredLogs),
                filteredLogs: filteredLogs,
                onClear: () => ref.read(logHistoryProvider.notifier).clear(),
                onPopOut: widget.onPopOut,
                onClose: widget.onClose,
              )
            else
            // 自定义顶部标题与操作栏，仅标题区域参与窗口拖拽，避免拦截控件点击。
            GlassmorphicContainer(
              width: double.infinity,
              height: 64,
              borderRadius: 0,
              blur: 15,
              alignment: Alignment.center,
              border: 0,
              linearGradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  isDark
                      ? Colors.white.withValues(alpha: 0.04)
                      : Colors.white.withValues(alpha: 0.40),
                  isDark
                      ? Colors.white.withValues(alpha: 0.01)
                      : Colors.white.withValues(alpha: 0.15),
                ],
              ),
              borderGradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.black.withValues(alpha: 0.04),
                  isDark
                      ? Colors.white.withValues(alpha: 0.03)
                      : Colors.black.withValues(alpha: 0.02),
                ],
              ),
              child: Container(
                padding: EdgeInsets.only(
                  left: Platform.isMacOS ? 80 : 20,
                  right: 20,
                ),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.06)
                          : Colors.black.withValues(alpha: 0.03),
                      width: 1,
                    ),
                  ),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final compact = constraints.maxWidth < 1280;
                    final secondaryStyle = theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    );
                    final toolbarButtonStyle = consoleToolbarButtonStyle(
                      theme,
                    );
                    return Row(
                      children: [
                        DragToMoveArea(
                          child: SizedBox(
                            key: const Key('consoleTitleArea'),
                            width: compact ? 320 : 360,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  context.l10n.t('console'),
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                ),
                                Text(
                                  context.l10n.t('consoleDescription'),
                                  key: const Key('consoleDescription'),
                                  maxLines: 1,
                                  softWrap: false,
                                  style: secondaryStyle,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        // 搜索占用剩余宽度，操作按钮连续排列在右侧。
                        Expanded(
                          child: SizedBox(
                            height: 36,
                            child: TextField(
                              controller: _searchController,
                              style: const TextStyle(fontSize: 12),
                              decoration: InputDecoration(
                                hintText: context.l10n.t('searchLogsHint'),
                                prefixIcon: const Icon(
                                  CupertinoIcons.search,
                                  size: 14,
                                ),
                                contentPadding: EdgeInsets.zero,
                                border: OutlineInputBorder(
                                  borderRadius: AppThemeSizes.radiusNavigation,
                                  borderSide: BorderSide(
                                    color: theme.colorScheme.outlineVariant,
                                  ),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: AppThemeSizes.radiusNavigation,
                                  borderSide: BorderSide(
                                    color: theme.colorScheme.outlineVariant,
                                  ),
                                ),
                                fillColor: theme.appColors.subtleSurface,
                                filled: true,
                              ),
                              onChanged: (value) => setState(
                                () => _searchQuery = value.trim().toLowerCase(),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ConsoleToolbarButton(
                          key: const Key('consoleKeyLogsFilter'),
                          tooltip: context.l10n.t('consoleKeyLogs'),
                          icon: Icons.filter_alt_outlined,
                          selected: _keyLogsOnly,
                          onPressed: () =>
                              setState(() => _keyLogsOnly = !_keyLogsOnly),
                        ),
                        const SizedBox(width: 8),
                        LocalLogCaptureButton(
                          filteredLogs: filteredLogs,
                          iconOnly: true,
                          iconButtonStyle: toolbarButtonStyle,
                        ),
                        const SizedBox(width: 8),
                        ConsoleToolbarButton(
                          tooltip: context.l10n.t('hideHeartbeats'),
                          icon: Icons.monitor_heart_outlined,
                          selected: _hideHeartbeats,
                          onPressed: () => setState(
                            () => _hideHeartbeats = !_hideHeartbeats,
                          ),
                        ),
                        const SizedBox(width: 8),
                        ConsoleToolbarButton(
                          tooltip: context.l10n.t('autoScroll'),
                          icon: Icons.vertical_align_bottom_rounded,
                          selected: _autoScroll,
                          onPressed: () =>
                              setState(() => _autoScroll = !_autoScroll),
                        ),
                        const SizedBox(width: 8),
                        ConsoleToolbarButton(
                          tooltip: context.l10n.t('consoleCopyFiltered'),
                          icon: CupertinoIcons.doc_on_doc,
                          onPressed: () => _copyAllLogs(filteredLogs),
                        ),
                        const SizedBox(width: 8),
                        ConsoleToolbarButton(
                          tooltip: context.l10n.t('clear'),
                          icon: CupertinoIcons.trash,
                          onPressed: () =>
                              ref.read(logHistoryProvider.notifier).clear(),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
            // 日志文本显示终端区域
            Expanded(
              child: Container(
                margin: const EdgeInsets.all(12),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: terminalBgColor,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: theme.appColors.subtleDivider,
                    width: 1,
                  ),
                ),
                child: filteredLogs.isEmpty
                    ? Center(child: Text(context.l10n.t('consoleNoLogs')))
                    : Scrollbar(
                        controller: _scrollController,
                        child: ListView.builder(
                          controller: _scrollController,
                          itemCount: filteredLogs.length,
                          itemBuilder: (context, index) {
                            return SelectionArea(
                              child: Text.rich(
                                _buildLogSpan(filteredLogs[index], theme),
                              ),
                            );
                          },
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
