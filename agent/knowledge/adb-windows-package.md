# AnyDeck Windows x64 构建与安装验证

## 使用入口

[Windows x64 Package](../../.github/workflows/windows-package.yml) 在 `codex/windows-actions`、`codex/windows-ui` 和 `main` 更新 Windows 工程、打包脚本、工作流或依赖配置时运行。工作流进入默认分支后，也可在 GitHub Actions 选择 **Run workflow** 和目标分支。仅使用只读仓库权限，不创建 Tag 或 Release。

- 下载成功运行的 `AnyDeck-windows-x64` 制品，解压外层归档后可选择安装 EXE 或完整解压绿色版 ZIP 并运行 `any_deck.exe`。不要单独复制主程序。
- 查看 `verify` 作业摘要和 `AnyDeck-windows-verification` 日志。`build` 成功后，`verify` 和 `ui` 分别在干净的 Runner 执行。三个作业均通过才算完整验证成功。构建成功后即可下载产物，仍需查看验证状态。

## 正式发布

v1.0.5 起，桌面发布工作流通过 `workflow_call` 调用同一份构建与安装验证，Windows 作业不接收 macOS 的私有密钥。独立验证通过后由上层发布作业统一上传 `AnyDeck-Windows-x64-Setup.exe`、`AnyDeck-Windows-x64.zip` 和 [Windows 安装说明](../distribution/INSTALL-Windows.md)，与 macOS 使用同一个版本和校验清单。中英文官网同步这两个入口并注明未签名。

## 构建与兼容

1. 根据 `.fvmrc` 在 Flutter Windows 发布清单内选择 stable x64，校验 SDK SHA256 后用 7-Zip 解压。使用锁定的 Pub 依赖，关闭仅适用于 macOS 私有制品的 Share Core。
2. [Windows Runner](../../windows/runner/flutter_window.cpp) 按 desktop_multi_window 的回调签名从控制器取得子引擎，并注册插件。主窗口首帧后显示，原生初始标题为 AnyDeck。主窗口使用 WS_POPUP 防止系统自动补回 WS_CAPTION，并保留缩放边框和系统菜单，防止原生标题栏重绘覆盖 Flutter。
3. [打包脚本](../../script/package_windows.ps1) 从 Visual Studio Redist 复制 x64 CRT，检查 Flutter 引擎、AOT 和应用资源。版本来自 pubspec.yaml。[Inno Setup](../../windows/AnyDeck.iss) 将程序装入当前用户的 `%LOCALAPPDATA%\Programs\AnyDeck`，创建开始菜单快捷方式。ZIP 和 EXE 取自同一个 Release 目录。

## 验收与故障定位

[验证脚本](../../script/verify_windows.ps1) 在另一个 Windows Runner 下载的制品上执行。已有安装时拒绝覆盖。核对两份 SHA256，静默安装并逐文件对照 ZIP，检查 HKCU 卸载项和快捷方式。启动已安装的程序，60 秒内须出现可响应的 AnyDeck 主窗口，再观察 30 秒。进程提前退出、无窗口或窗口无响应均失败。

关闭主窗口会隐藏到托盘，因此在卸载前定向结束本次启动的进程树。安装成功后即使启动验证失败仍尝试卸载。检查安装目录、快捷方式、卸载项和进程，不删除用户偏好。安装和卸载各限时 120 秒。

此流程覆盖未签名的 x64 安装包。开发工具预装环境不能代表所有用户电脑。ADB、HDC 等外部工具仍依赖用户配置，设备连接、Rust 投屏、私有互传、交互操作和系统兼容性需另行验收。

## 已安装 EXE 的截图和交互回归

`ui` 从同一次工作流下载制品，通过 `./script/verify_windows.ps1 -CheckUI` 复用校验、静默安装、进程回收和卸载检查。[窗口脚本](../../script/windows_ui.ps1) 使用已安装的 `any_deck.exe` 的 PID 获取窗口。脚本不向应用注入调试入口或预设偏好，不连接本地 USB 设备。

- Windows PowerShell 在 STA 中操作桌面。Windows UI Automation 只能定位 Flutter 容器，因此按 100% 缩放、浅色初始主题、980 × 680 外窗的相对坐标点击，先确认点击位置属于目标窗口。布局或 Runner 显示参数变动时，需要重新检查坐标和取样区域。
- `PrintWindow` 抓取 Flutter 视图。脚本验证内容区的明暗分布，对同一帧做状态检查并写入 PNG。另在内存中对照桌面可见的标题区域，从第一行起检查底色连续和关闭图标。缩放边框由 Win32 计算，点击按客户区定位，最大化时校验客户区与桌面工作区的原点和宽高一致。每个状态最多重试 8 秒。校验失败保留最后一帧，工作流仍上传已有日志和截图。
- 下载 `AnyDeck-windows-ui` 后解压，打开 `ui.html` 查看原图，`ui.txt` 记录通过的步骤和尺寸。共 20 张图，窄窗口按顶栏导航定位。00 检查缺少 ADB 时的安装入口，01–03 检查重新检测后 ADB 就绪、列表与设备墙选中背景，03a–03c 检查模拟器、投屏接收和系统版本，04–05 检查控制台开合，06–10 检查设置、深浅色和中英文切换并回读 SharedPreferences，其中 07a、07b 复查深色设备页与接收页，11–14 检查最大化、还原、返回首页及缩小至 760 × 600 外窗。
- 此流程只检查无设备时的交互状态、主题、语言、窗口和画面。像素检查不能代替文字内容与布局审查。Runner 缺少外部 CLI 时，需区分环境提示、日志告警和窗口启动失败。不要在包含私人数据的自托管桌面运行或上传截图。

## 三项回归的验证边界

- UI 作业先校验 Google 官方 Windows Platform-Tools 37.0.4 的 SHA256。仅对 UI 子进程移除 ANDROID_HOME 和 ANDROID_SDK_ROOT，首次截图后才解压至 `%APPDATA%\github\AnyDeck\tools`，不改 PATH。点击重新检测，核对安装入口消失和指定路径的 adb.exe 进程。该步骤模拟下载完成，不覆盖一键下载的网络流程。工具仅供临时 Runner 使用，不随包分发。
- 未安装时保留中英文引导和设备发现退避，安装后重新解析应用目录、Android SDK 及 PATH，复用已就绪的结果更新诊断计数。用户显式指定的工具路径仍优先。Windows 在工具目录执行设备发现和服务启动，避免后台 ADB Server 占用安装目录。卸载验证保留外部 ADB 服务。Windows 没有注册 DLNA 原生播放器，名称同步跳过原生标题调用，未增加 Windows 播放能力。
- 两个验证作业按 PID 检查主进程日志。缺失日志、插件未注册、DLNA 标题更新失败、ADB 进程启动失败或设备监听的 AdbException 都视为失败。完整应用日志不上传。人工逐张检查 15 张原图，重点核对首次引导、控制台及最大化和还原时的窗口控件。
