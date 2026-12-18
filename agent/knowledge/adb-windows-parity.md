# AnyDeck Windows 功能适配

## 第一阶段 · 宿主能力与托盘

- 单台、批量、应用列表和应用详情投屏在读取 Riverpod 原生会话前统一检查 HostMediaCapabilities。缺少组件时只显示本地化提示，避免先创建子窗口或加载动态库。Windows 诊断采用同一判定，不能用外部 scrcpy 版本代替内置投屏。
- 音频播放、电脑端录屏、内置投屏和 iOS USB 采集单独判断。缺少电脑端录屏时忽略已有强制选项，继续检查设备端 screenrecord。macOS 仍由原服务验证动态库和资源。
- Windows 的 tray_manager 调用 Win32 IMAGE_ICON。CMake 清理并复制 Flutter 资源后再安装 Runner 的多尺寸 ICO。macOS 继续使用原 PNG 模板。
- 只做代码验证。运行 `script/flutter.sh test --no-pub test/windows_host_media_test.dart test/service_diagnostic_probes_test.dart test/host_screen_record_provider_test.dart test/audio_forward_controller_test.dart test/virtual_camera_tray_menu_test.dart test/device_batch_capture_save_test.dart test/device_batch_toolbar_test.dart`。组件缺失时不得为诊断启动外部进程。托盘显示和物理设备操作不在以上测试范围内。

## 第二阶段 · 无设备进程回归

- `script/flutter.sh test --no-pub test/windows` 临时编译独立 Dart CLI，向测试 Isolate 注入绝对路径。设备、文件及网络连接状态均隔离在临时目录，不访问 ADB Server。固定地址使用文档保留地址。
- 覆盖 USB 在线、未授权和离线解析，错误无线序列号断开，APK 安装成功与失败、卸载，中文与空格路径文件推拉，PNG 字节，按路径停止录屏后拉取，Logcat 与交互终端进程回收。录屏输出为测试字节，仅验证命令、生命周期和文件取回。
- Windows 工作流通过 `code_only` 复用编译过程。适配分支仅运行代码测试、Release 编译和资源校验，跳过分发、安装和 UI。原发布调用默认保留安装及 UI 验证。
