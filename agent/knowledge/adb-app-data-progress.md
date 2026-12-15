# AnyDeck Android 应用数据备份与恢复进度

## 使用入口和范围

应用列表或网格右键、应用详情操作卡、投屏窗口的前台应用快捷操作共用进度弹窗。原先只在开始和结束时发出短提示，耗时较长时看不到正在执行的步骤。现在选定备份目录或恢复文件后显示应用名、当前阶段和进度条，操作结束后关闭进度框，并通过顶部提示给出备份路径、恢复结果或错误。

主窗口保留恢复前的覆盖确认。取消确认或文件选择不会执行备份与恢复。投屏快捷菜单点击后即关闭，先取得窗口 Navigator 和服务，文件选择器返回后仍能在原窗口显示进度。没有新增跨窗口消息、Provider、依赖或设备轮询。

## 执行路径和进度依据

[AppDataBackupService](../../lib/core/apps/app_data_backup_service.dart) 通过 `getprop ro.build.version.sdk` 选择备份方式。恢复根据所选文件的扩展名分流。下表中的命令省略了设备参数，均由现有 AdbService 执行。

| 条件 | 执行方式 | 进度显示 |
| --- | --- | --- |
| API ≤ 30 优先备份，或恢复 `.ab` 文件 | `adb backup -f <file.ab> -noapk <package>` 或 `adb restore <file.ab>` | 提醒留意手机确认，命令运行期间显示不定进度条 |
| API ≥ 31、版本未知或旧版备份未成功 | `adb exec-out run-as <package> tar` 将应用数据目录打包到标准输出，流式写入本地 `.tar` | 打包和传输同时进行，归档总大小未知，显示不定进度条和已接收字节 |
| 恢复 `.tar` | 本地文件流通过标准输入传给 `adb exec-in run-as <package> tar` 解包 | 文件大小已知时，按当前已读字节数除以文件总字节数显示传输百分比 |
| `run-as` 失败 | Root 备份通过 `su` 在设备端打包后 `adb pull`。Root 恢复通过 `adb push` 上传，再解包，按原逻辑处理属主和 SELinux 上下文 | 原有命令接口只返回最终结果。按打包、下载或上传、恢复权限、收尾等实际步骤显示不定进度条，清空前一次传输的计数 |

`run-as` 依赖应用的调试权限。Root 路径依赖设备已经具备并允许使用相应权限。进度显示不改变这些条件。恢复可能覆盖应用当前数据，进度百分比只表示本次文件传输量，无法证明应用能读取恢复后的数据。

## 实现和异常处理

- [AppDataProgress](../../lib/core/apps/app_data_progress.dart) 按操作保存阶段、传输量和可选总量。通过可选的 `onProgress` 回调更新。二进制流仅计数，首块及时反馈，中间更新至少间隔 100 ms。流关闭后显示收尾状态，继续等待 ADB 退出。
- [主窗口动作](../../lib/features/apps/dashboard_apps_actions.dart) 和[投屏快捷操作](../../lib/app/window/mirror/controller/mirror_app_quick_actions_controller.dart) 共用[文件选择与任务入口](../../lib/features/apps/controller/app_data_action.dart)。[进度弹窗](../../lib/features/apps/widgets/app_data_progress_dialog.dart) 使用当前窗口的主题和[中英文文案](../../lib/app/l10n/tables/app_l10n_app_data.dart)，只更新自身。任务运行时拦截遮罩点击和返回，结束时只关闭自己的路由。
- 备份成功要求命令成功并生成非零字节文件，未做归档内容完整性校验。恢复时管道写入异常会进入失败处理。流式命令沿用 10 分钟超时，超时后终止进程并阻止迟到的进度覆盖下一阶段。Root 上传或下载结束后尝试删除本次设备临时文件。

## 验证和待验边界

```bash
script/flutter.sh test --no-pub test/app_data_backup_service_test.dart test/app_data_progress_dialog_test.dart test/apps_tab_context_menu_test.dart test/mirror_app_quick_actions_dialog_test.dart test/business_actions_theme_test.dart
```

2026-12-15，以上 5 个测试文件共 39 项通过。使用临时文件、可控进程及文件选择器替身验证二进制传输、比例、等待退出、空文件、管道异常、Root 回退与清理、右键恢复确认、投屏快捷菜单卸载、英文暗色窄窗和上层弹窗保留。

未启动桌面 App 或读写真机。后续真机验收使用可覆盖的测试应用，分别验证旧系统手机确认、可调试应用的大文件备份与恢复、Root 授权和拒绝、传输中断。成功后核对备份文件与应用内测试数据，失败时核对结果提示及设备临时文件清理情况。
