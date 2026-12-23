# AnyDeck Windows 功能适配

## 第一阶段 · 宿主能力与托盘

- 单台、批量、应用列表和应用详情投屏在读取 Riverpod 原生会话前统一检查 HostMediaCapabilities。缺少组件时只显示本地化提示，避免先创建子窗口或加载动态库。Windows 诊断采用同一判定，不能用外部 scrcpy 版本代替内置投屏。
- 音频播放、电脑端录屏、内置投屏和 iOS USB 采集单独判断。缺少电脑端录屏时忽略已有强制选项，继续检查设备端 screenrecord。macOS 仍由原服务验证动态库和资源。
- Windows 的 tray_manager 调用 Win32 IMAGE_ICON。CMake 清理并复制 Flutter 资源后再安装 Runner 的多尺寸 ICO。macOS 继续使用原 PNG 模板。Windows 和 macOS 在 `setIcon` 后调用 `trayManager.setToolTip` 设置软件名称 `AnyDeck`（Linux 端未实现 `setToolTip` 故跳过）。
- 只做代码验证。运行 `script/flutter.sh test --no-pub test/windows_host_media_test.dart test/service_diagnostic_probes_test.dart test/host_screen_record_provider_test.dart test/audio_forward_controller_test.dart test/virtual_camera_tray_menu_test.dart test/device_batch_capture_save_test.dart test/device_batch_toolbar_test.dart`。组件缺失时不得为诊断启动外部进程。托盘显示和物理设备操作不在以上测试范围内。

## 第二阶段 · 无设备进程回归

- `script/flutter.sh test --no-pub test/windows` 临时编译独立 Dart CLI，向测试 Isolate 注入绝对路径。设备、文件及网络连接状态均隔离在临时目录，不访问 ADB Server。固定地址使用文档保留地址。
- 覆盖 USB 在线、未授权和离线解析，错误无线序列号断开，APK 安装成功与失败、卸载，中文与空格路径文件推拉，PNG 字节，按路径停止录屏后拉取，Logcat 与交互终端进程回收。录屏输出为测试字节，仅验证命令、生命周期和文件取回。
- Windows 工作流通过 `code_only` 复用编译过程。适配分支仅运行代码测试、Release 编译和资源校验，跳过分发、安装和 UI。原发布调用默认保留安装及 UI 验证。

## 第三阶段 · Windows 原生音视频

- Windows CMake 使用仓库指定的 Cargo 工具链、MSVC 和 Windows SDK，在安装目录生成 anydeck_device_bridge.dll。Rust 根据目标选择 Windows 实现，复用原有 scrcpy 传输、重连、控制 socket、会话表和 PCM 重试机制。macOS 继续编译 VideoToolbox、AudioQueue 和原生 AirPlay 代码。
- Windows H.264 MFT 在会话线程解码 Annex-B，支持独立 SPS/PPS 包和输出尺寸重新协商。NV12 依据步长和显示区域转成 RGBA。每个会话保留最新帧，Flutter 光栅线程通过 Arc 租约读取，释放回调归还。Windows 音频采用独立的 48 kHz 立体声 WinMM 环形缓冲，静音只清空当前会话。
- 主引擎和每个子引擎各自注册 anydeck/rust_texture，接收 track、register、unregister、untrack 和 probe。按帧通知引擎，无定时轮询。窗口销毁先关闭监听再释放未正常结束的会话。Dart 以 EXE 同目录绝对路径打开 DLL。诊断检查所需符号、原生通道以及内置服务资源。
- 在 Windows 使用 `cargo test --manifest-path rust/device_bridge/Cargo.toml --locked --no-default-features --lib -- video::tests mirror_audio::tests pcm_playback::tests worker::tests`。仓库内固定 H.264 测试图案覆盖解码、裁切和帧租约，回环 socket 覆盖握手与控制。没有连接手机或验证扬声器。

## 第四阶段 · 鸿蒙投屏与采集

- 鸿蒙桥接 JAR 的 Main.class 版本为 65。Windows 启动时依次查找配置的 Java、IDE 自带运行时和 PATH，要求 Java 21 及以上。沿用 HDC 和本机 sidecar 端口协议。macOS 保持原有 java 启动方式。
- 电脑端录屏按 DLL 导出选择，复用 Rust 的 H.264/AAC 封装和按会话停止流程。手机监听、摄像头和剪贴板由用户手动开启。Windows 电脑扩展页提供监听和剪贴板，macOS 继续使用原系统扩展设置。
- 快门只读取当前引擎注册的纹理。Dart FFI 取得帧租约后交给独立 Isolate 旋转并编码 JPEG，结束或失败均归还。前镜头逆时针、后镜头顺时针旋转 90°。
- Windows CI 将 Release DLL 复制到独立临时目录。运行 `tool/verify_windows_media.dart` 编译出的测试程序，向本机投屏端口发送固定 H.264 数据，检查首帧、画面尺寸、反控字节、JPEG 文件和会话关闭。测试不启动 AnyDeck。设备录屏、扬声器、摄像头和 HDC 真机行为仍待实际环境验收。

## 第五阶段 · 桌面集成

### 安装包分析

- Windows 的 CMake 构建复用 rust/apk_inspector，产物 anydeck-apk-inspector.exe 位于 EXE 同目录。资源管理器通过用户级 OpenWithProgids 提供 APK、APKS、AAB 和 XAPK 的“打开方式”，不强制修改系统默认关联。
- 启动参数按文件独立传递，主窗口初始化 ApkOpenCoordinator 后等待首帧再派发。详情预览与安装分开，打开文件不会触发安装。macOS 保留原生 ready/openFiles 以及 Helpers 路径。
- 运行 `cargo test --manifest-path rust/apk_inspector/Cargo.toml --locked --lib --bins`，以及 Flutter 的 local_apk、apk_window_open、apk_install_coordinator、apk_details_page 定向测试。

### 登录项和主窗口热键

- Windows 仅在用户开启后写入 HKCU Run。开关、系统禁用状态与实际路径独立检查，不覆盖其他安装的值。卸载时只清理匹配当前 EXE 的登录项。
- Windows 原有 Ctrl+1 等单修饰键留在应用内。Ctrl+Shift、Ctrl+Alt、Alt+Shift 或 Meta 组合通过主引擎绑定，先申请新组合再释放旧组合。窗口销毁时注销。macOS 仍用原来的键码表和全局判定。
- 定向测试使用 MethodChannel mock，不更改主机登录项、键盘或注册表。实际桌面热键竞争、系统禁用和卸载需在 Windows 上另验。

### 更新

- Windows x64 正式版按 script/publish_desktop.py 的公开附件名 AnyDeck-Windows-x64-Setup.exe 匹配，限定仓库和对应版本。缺少摘要时仅提示手动下载。沿用分段下载，EXE 与 macOS ZIP 缓存分离。
- 用户点击“退出并安装”后重查文件类型、版本、长度和 SHA-256，成功打开当前用户安装向导后才请求正常退出。未实现 Authenticode 签名验证，不以摘要替代签名提示。绿色版打开同一安装向导。
- 测试通过本机 HTTP 和临时文件验证缓存、篡改、降级与交接顺序，不实际执行安装器。

### 系统通知

- Windows 安装包开始菜单快捷方式与 Runner 使用 solomanlove.AnyDeck。WinRT Toast 接入现有通知通道，设备消息只插入 XML 文本节点。来件动作只取自通知本身，普通 payload 不能指定接收动作。Flutter 未就绪的回调在当前进程排队，当前进程退出后的点击唤起仍待实现。
- 缺少快捷方式或禁用通知时保留应用内来件确认。测试用独立 MethodChannel 覆盖状态、发送、点击队列和按前缀清理。Windows 仅编译验证同时检查 Inno 脚本，不执行安装器。

## 第六阶段 · 局域网

### DLNA

- Windows 通过 media_kit_libs_windows_video 随包携带 libmpv-2.dll，SSDP 和 SOAP 沿用现有服务，所有媒体直接进入独立 Flutter 播放窗口。Windows 服务保存首帧前的音量和静音状态，播放控件经主窗口串行处理。macOS 仍优先 AVPlayer，保留原有回退逻辑。
- Windows 定向测试在回环 HTTP 上发送播放、暂停、继续、定位和音量等 SOAP 命令。播放器替身检查没有调用 AppKit 通道。未访问公网媒体或验证真实窗口。

### 网络识别

- Windows 用 IP Helper 读取物理网卡和前缀，用 WLAN 当前关联结果读取 SSID。只认可名称匹配、授权成功、地址可用的结果，不查询历史 Wi-Fi 配置。自动共享沿用按需网络观察，异常时清空可信身份。位置设置仅在用户操作后打开。
- 互传使用当前选定网卡的前缀计算广播地址。固定快照覆盖中文网卡、VPN、拒绝授权、链路本地地址、SSID 不一致和非 /24 网段。

### 文件互传

- 公开仓库只处理路径、IPC 3、进程边界和制品校验。Windows 只读取安装目录 ShareCore/anydeck-share-core.exe，拒绝未配置锁定摘要、缺失、符号链接和哈希不符的制品。独立构建脚本 script/build_windows_share.ps1 接收已审核的自包含 EXE 及独立发布的 SHA-256，运行时仍需通过 hello 能力协商。
- 现有 script/share_core.lock.json 仅有 macOS 包。公开 Windows 工作流继续关闭私有入口。未获得 Windows 私有制品前，只能验证互传路径、进程契约和模拟收发，不能声称 Windows 可互传。

### AirPlay

- 使用现有 UxPlay 协议核心。旧 Rust RTSP 实现仅做协议回归，会拒绝媒体 SETUP。Windows 通过 UCRT64 工具链单独构建协议 DLL，按接口指标选择物理 IPv4 网卡。Bonjour 动态库限定系统目录，不从当前目录加载。

- Windows UxPlay 通过 Rust 的 raw-dylib 接口调用。独立 MFT 工作线程处理解码和释放，主窗口与镜像窗口分开订阅同一帧。音频用锁定源码编译的 FFmpeg，仅启用 AAC、ALAC 和重采样，输出 48 kHz 立体声 PCM。
- Windows CI 在 Flutter 前执行 script/windows_airplay.ps1。CMake 仅在协议和音频模块均存在时开启 airplay-uxplay。macOS 保留原音视频模块。检查 DLL 依赖时同时复制协议目录的运行库。

- Windows AirPlay 在启动接收前检查桥接符号与系统 Bonjour。HTTP 视频与 DLNA 使用两个独立的子窗口事件通道，音量、暂停、进度、定位和结束状态按各自媒体代次传递。仅使用窗口替身、静态素材和本机回环，未做 Bonjour 发布、真实手机或公网视频测试。

## 第七阶段 · iOS 自动化

Windows 主引擎注册 iOS 控制网关。图标和截图回退通过 python.exe 访问 Apple Mobile Device Service 的本机 usbmux 端口 27015，macOS 沿用 python3 和 Unix socket。测试编译独立模拟 CLI，配合本机 WDA HTTP 服务验证手势、按键、输入、页面和停止清理，不访问设备。需要用户已有的 go-ios、转发工具、开发者环境及已签名 WDA，测试未签名或部署 WDA。

## 第七阶段 · Windows 虚拟设备

- `script/windows_extensions.ps1 -Target microphone` 锁定 VirtualDrivers/Virtual-Audio-Driver 源码和 WDK，生成采集专用的 AnyDeckMicrophone.sys、INF，禁用播放设备和示例文件输出。上游 LICENSE 和 THIRD_PARTY_NOTICES.md 随独立构建目录保留。仅 Windows 11 x64 编译，未签名、未安装，安装包不分发。
- 手机 PCM 通过指定硬件 ID 和 WaveMicArray1 的专有 KS 属性写入，20 ms 每包，最多 120 ms，超过 200 ms 无数据则清空。不上送到默认音箱。模拟环形缓冲区，无法代替真实 PortCls 权限和时序验证。
- `script/windows_extensions.ps1 -Target camera` 从锁定的 tshino/softcam 构建 x64 DirectShow 用户态过滤器，独立 CLSID、名称、共享内存和互斥量。保留上游 MIT LICENSE，未签名、未注册。CI 不更改系统设置。

## 第七阶段 · Windows iOS 采集和录屏

- 构建前用 `python script/windows_ios_usb.py` 从固定 Git 版本获取 MIT 授权的 QuickTime 协议解析，编译独立的 x64 Go 进程，保留 LICENSE。设备选择核对 Apple VID、完整 UDID、接口子类及双向 Bulk 端点。只枚举 AnyDeck 的设备接口 GUID，未绑定时明确报错。常规 Apple Mobile Device Service 本身不能代替该接口。
- `windows/ios_usb/AnyDeckUsb.inx` 是未签名的 WinUSB 子接口绑定模板。没有从实机确认 PID、MI 和活动配置，不能直接安装。禁止将未核对的硬件 ID 套用于整个复合设备。控制请求需要独立可访问的控制接口，切换配置和与原有 usbmux 并行工作的能力待实机验证。
- 媒体进程的有界管道输出 H.264 和 48 kHz 双声道 PCM。Rust 解码首帧后才注册 Flutter 纹理。Windows USB 与 AirPlay 镜像录屏共用 H.264/AAC MP4 封装，等待关键帧，macOS 继续使用 AVFoundation MOV。未验证实际设备的音画同步、旋转和休眠恢复。
- 验证程序在临时目录用测试图案代替 USB 进程，检查 Windows Release DLL 解码、录屏与停止。该回环不加载驱动，也不构成硬件可用性证明。

## 逐项复核补充

- Windows 设备抽象层（DAL）和性能采集优先使用原生桥，HDC、go-ios 保留用户指定路径。DevEco Studio 区分 IDE 和模拟器目录，侧栏手动展开收起与标题栏分别处理。
- 电脑扩展的蓝牙发送使用 Windows 已配对设备列表、RFCOMM 和 OBEX Object Push，无需文件互传私有核心。只验证模拟应答与页面状态，远端设备必须支持接收。
- Windows 在线图标缺失时，通过 HDC 临时读取不超过 64 MiB 的 HAP，使用内置解析器读取同模块的命名 PNG 或 WebP 资源，上限 4 MiB。未覆盖编译后的资源索引和分层图标，失败时保留原占位。macOS 不调用该回退。
