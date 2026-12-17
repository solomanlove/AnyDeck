# AnyDeck Linux x64 构建与验证

[Linux x64 Package](../../.github/workflows/linux-package.yml) 在 main、build/linux-actions 的相关文件推送时触发，也支持手动运行和其他工作流调用。工作流只读，不自行发布。选择通过 build 和 verify 的运行，下载 AnyDeck-linux-x64，解开外层 ZIP 后执行以下命令。

```bash
sha256sum -c SHA256SUMS
tar -xzf AnyDeck-linux-x64.tar.gz
./bundle/any_deck
```

## 构建和运行条件

Ubuntu 24.04 x64 需要 GTK 3、Ayatana AppIndicator、SQLite 和 OpenGL。工作流查询 .fvmrc 指定的 Flutter stable x64 并校验 SHA256，使用 pubspec.lock 安装依赖，关闭 macOS 私有 Share Core。应用目录中的 data 和 lib 必须与可执行文件一起保留。ADB 需要用户安装并配置，验证用的模拟命令不包含在发行包中。

## 验收和定位

1. 构建机运行 ADB 命令、设备状态更新、筛选和工作区导航测试。GTK 初始标题与 Flutter 本地化标题均为 AnyDeck。
2. [验证脚本](../../script/verify_linux.py) 在另一台 Ubuntu Runner 校验下载目录的 ELF 架构和动态依赖，在 D-Bus、Xvfb 与软件渲染环境下启动 Release。60 秒内应看到属于该进程的 AnyDeck 窗口，且程序须从模拟的 adb devices -l 取得序列号并读取该设备 SDK。持续观察 30 秒，退出或窗口消失即失败。临时 HOME 隔离偏好和工具，结束时回收程序进程组。
3. 在 AnyDeck-linux-verification 中核对 desktop.png、app.log 和 adb.log。模拟命令覆盖设备识别和属性查询，未覆盖真实 USB 权限、Wayland、音视频或持续连接。真机验收需使用已授权的 Android 设备，对照 `adb devices -l` 检查列表、进入工作区读取系统版本，再拔线确认离线变化。
4. 修改验证脚本时运行 `python3 -m unittest discover -s test/script -p test_linux_verification.py`，覆盖错误架构、缺库、错误序列号和仅执行枚举的失败情况。
