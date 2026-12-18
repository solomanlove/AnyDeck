# AnyDeck Windows x64 构建与安装验证

## 使用入口

[Windows x64 Package](../../.github/workflows/windows-package.yml) 在 `codex/windows-actions` 和 `main` 更新 Windows 工程、打包脚本、工作流或依赖配置时运行。工作流进入默认分支后，也可在 GitHub Actions 选择 **Run workflow** 和目标分支。仅使用只读仓库权限，不创建 Tag 或 Release。

- 下载成功运行的 `AnyDeck-windows-x64` 制品，解压外层归档后可选择安装 EXE 或完整解压绿色版 ZIP 并运行 `any_deck.exe`。不要单独复制主程序。
- 查看 `verify` 作业摘要和 `AnyDeck-windows-verification` 日志。只有两个作业都通过，才认定该次安装包验证成功。构建成功后即可下载产物，仍需查看验证状态。

## 正式发布

v1.0.5 起，桌面发布工作流通过 `workflow_call` 调用同一份构建与安装验证，Windows 作业不接收 macOS 的私有密钥。独立验证通过后由上层发布作业统一上传 `AnyDeck-Windows-x64-Setup.exe`、`AnyDeck-Windows-x64.zip` 和 [Windows 安装说明](../distribution/INSTALL-Windows.md)，与 macOS 使用同一个版本和校验清单。中英文官网同步这两个入口并注明未签名。

## 构建与兼容

1. 根据 `.fvmrc` 在 Flutter Windows 发布清单内选择 stable x64，校验 SDK SHA256 后用 7-Zip 解压。使用锁定的 Pub 依赖，关闭仅适用于 macOS 私有制品的 Share Core。
2. [Windows Runner](../../windows/runner/flutter_window.cpp) 按 desktop_multi_window 的回调签名从控制器取得子引擎，并注册插件。主窗口首帧后显示，原生初始标题为 AnyDeck。
3. [打包脚本](../../script/package_windows.ps1) 从 Visual Studio Redist 复制 x64 CRT，检查 Flutter 引擎、AOT 和应用资源。版本来自 pubspec.yaml。[Inno Setup](../../windows/AnyDeck.iss) 将程序装入当前用户的 `%LOCALAPPDATA%\Programs\AnyDeck`，创建开始菜单快捷方式。ZIP 和 EXE 取自同一个 Release 目录。

## 验收与故障定位

[验证脚本](../../script/verify_windows.ps1) 在另一个 Windows Runner 下载的制品上执行。已有安装时拒绝覆盖。核对两份 SHA256，静默安装并逐文件对照 ZIP，检查 HKCU 卸载项和快捷方式。启动已安装的程序，60 秒内须出现可响应的 AnyDeck 主窗口，再观察 30 秒。进程提前退出、无窗口或窗口无响应均失败。

关闭主窗口会隐藏到托盘，因此在卸载前定向结束本次启动的进程树。安装成功后即使启动验证失败仍尝试卸载。检查安装目录、快捷方式、卸载项和进程，不删除用户偏好。安装和卸载各限时 120 秒。

此流程覆盖未签名的 x64 安装包。开发工具预装环境不能代表所有用户电脑。ADB、HDC 等外部工具仍依赖用户配置，设备连接、Rust 投屏、私有互传、交互操作和系统兼容性需另行验收。
