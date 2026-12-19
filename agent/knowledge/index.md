# Knowledge Index (AI 需求与知识库索引)

本索引用于管理 AnyDeck 项目内已实现的需求与业务机制知识库 (Knowledge)。所有的 AI 助手在进行二次开发或优化相关需求前，应根据本索引的指引，优先调取对应模块的知识库文档。

## 知识库列表

### 1. 业务与机制知识 (Business & Mechanisms)

| Knowledge | 中文名 | 状态 | 用途 | 关联模块 |
| --- | --- | --- | --- | --- |
| [adb-windows-parity](adb-windows-parity.md) | Windows 功能适配 | active | 宿主能力、投屏诊断、托盘和跨平台回归验证 | `windows/`, `core/scrcpy/`, `features/diagnostics/` |
| [anydeck-ui-rules](anydeck-ui-rules.md) | AnyDeck 桌面 UI 规则 | active | 从归档会话汇总已实施的水波纹、菜单、电脑扩展来源设备品牌 Logo 及 USB、TCP/IP、Wi-Fi 标签、配色、图标与间距、开关尺寸与点击范围、滚动和入口规则，附对应实现与验证入口 | `app/theme/`, `features/` |
| `adb-development-toolchain` | 多机开发工具链统一 | active | Flutter 3.50.0、Material 与 Cupertino 独立包迁移、Rust/Cargo、CocoaPods 固定版本，初始化/检查、CLI/IDE/CI 共用入口和 SDK 补丁边界 | `.fvmrc`, `pubspec.yaml`, `rust-toolchain.toml`, `Gemfile`, `script/`, `.github/workflows/` |
| `adb-flutter-test-isolation` | Flutter 测试隔离与异步回归 | active | Flutter 3.50.0 失败/挂起修复，平台与 FakeAsync 隔离、默认在线筛选与概览窄屏回归、Tracker 订阅、UDP 释放、WDA 超时注入及 CI 全量门禁 | `test/`, `core/device_share/`, `core/providers/`, `features/overview/`, `.github/workflows/` |
| [adb-platform-tools-download](adb-platform-tools-download.md) | ADB 自动选源与安装 | active | 三源并行测速、失败与低速切换、稳定版 SHA-256 校验、下载速度、临时目录自检与替换 | `core/adb/`、`features/devices/widgets/` |
| [adb-device-quick-start](adb-device-quick-start.md) | 首次设备连接与快速上手 | active | 三平台内嵌教程、历史与进度恢复、启动检测复用、首次连接推荐和手动帮助入口 | `features/devices/`、`features/overview/` |
| `adb-device-system-version-sort` | 设备系统版本排序 | active | 系统版本表头升降序、数字分段与 API 比较、未知值置底、在线/投屏优先及视图筛选回归 | `features/devices/` |
| `adb-device-groups` | 设备平台与自定义分组 | active | 默认 Android/Harmony/iOS 自动归类、自定义多成员分组、物理身份升级、串行本地持久化、组合筛选、读写失败重试、统一菜单背景与平台 Logo、管理分组等宽下拉菜单、固定操作区、名称输入和独立滚动的紧凑成员列表、窄屏回归 | `core/device_groups/`, `features/devices/` |
| `adb-device-workspace-diagnostics` | 设备墙与全局服务诊断 | active | 紧凑手机墙/列表、在线设备预览进入工作区、投屏按钮单行显示与极窄卡片图标提示、完整版本与横排多通道状态、设备提示的 AXTree 语义修复、设备墙连接短名与离线提示精简、无 IP 时操作区上移、截图居中铺满与品牌封面白底、恢复原侧栏与主题隔离、图标连接菜单、原品牌Logo与设备标签、可见设备自动截图与有界并发、显式批量选择、本机 IP 状态栏按 Tab 显示、与标题栏共用背景及图文同色、网络详情在工作区左下角展开、十二项服务启动自检、最近状态本地保存与手动复查、ADB/HDC/iOS 连接服务手动重启、文件互传能力判断与局域网设备共享空闲状态、开发者入口复用与验证边界 | `features/devices/`, `features/diagnostics/`, `core/diagnostics/` |
| `adb-device-batch-toolbar` | 设备批量管理单行工具栏 | active | 设备列表与设备墙响应式对齐、批量卡片连接徽标与图文操作分组、批量工具栏居左与中性色配色、筛选/视图/分组与批量选中灰色统一、固定顺序直接操作、全选计数与三态、列表表头原位替换、窄屏横向滚动、平台能力与防重复执行、批量截图与录屏跟随文件保存设置、定时截图目录回读及回归边界 | `features/devices/`, `app/l10n/`, `test/` |
| `adb-custom-os-detection` | Android 厂商系统版本识别 | active | 多品牌 getprop 属性巡检、Oplus/OnePlus 与 OriginOS 兼容字段分流、显式 ROM 名称、刷机优先级、原生 Android 兜底及测试/真机验证边界 | `core/device_info/`, `app/l10n/`, `features/overview/` |
| [adb-android-memory-page-size](adb-android-memory-page-size.md) | Android 内存页大小 | active | 分组 ADB 采集、4 KB / 16 KB 展示、旧缓存与异常回退、真机和模拟器验证 | `core/device_info/`, `features/overview/` |
| `adb-macos-debug-destination` | macOS arm64e 构建兼容 | active | Debug generic destination、SDK 可恢复修复、Release 架构归一与打包脚本传参 | `macos/`, `script/` |
| `adb-rust-host-recording` | Rust 电脑本地音视频录制 | active | 内置 server 5.1、H.264/AAC MP4、录制收尾与取消、各入口录屏文件的顶部提示与打开操作、有界背压与无线突发修复、真机验证边界 | `rust/device_bridge/src/recording/`, `lib/core/scrcpy/`, `features/screenshot/` |
| [小米文件互传](adb-xiaomi-share-integration.md) | 小米系统分享与统一入口 | experimental | IPC 3 能力判断、本次运行的匿名设备标识、批次确认、历史与验收边界 | `nearby_share/`, `harmony_share/`, 私有 Share Core |
| `adb-honor-share-poc` | 荣耀文件互传与统一入口 | experimental | Rust双协议/媒体预览、发送开始事件兼容、间歇回传诊断与有损/重复包完整性回归、实际UI视频与双架构边界 | `nearby_share/`, `harmony_share/`, 私有 `AnyDeck-Share-Core` |
| [adb-macos-dual-architecture](adb-macos-dual-architecture.md) | macOS 双架构构建发布 | active | 原生 arm64/x86_64 matrix、私有制品锁定、安装包与 helper 验证、发布合并、官网入口、首页新版提示、更新弹窗固定版本栏与下载进度、仅显示目标版本的更新内容、更新检查与下载的系统 HTTPS 代理、连接超时与浏览器下载、断点续传与校验、原子替换及回滚 | `.github/workflows/`, `macos/`, `script/`, `lib/core/update/` |
| `adb-developer-options-layout` | 开发者页面头部布局 | active | 模式开关移入正文、设置返回按钮与空白拖拽区、宽窄布局、主题与中英文、开关保存和入口激活回归 | `features/developer/`, `app/l10n/` |
| [adb-linux-package](adb-linux-package.md) | Linux x64 构建与验证 | active | Rust 投屏、AppImage、DEB、独立 Ubuntu Runner 窗口与模拟 ADB 验证、正式版制品合并 | `.github/workflows/`、`linux/`、`script/` |
| [adb-windows-package](adb-windows-package.md) | Windows x64 打包与安装验证 | active | Flutter Release、ZIP 与 Inno Setup EXE、独立 Runner 校验安装文件、主窗口启动与卸载残留、已安装 EXE 的 15 张截图、ADB 重新检测、DLNA 日志与标题栏检查、桌面正式版联合发布 | `.github/workflows/`, `windows/`, `script/` |
| [adb-github-macos-release](adb-github-macos-release.md) | macOS ad-hoc 自动打包发布 | active | macOS 双架构、Windows 与 Linux x64 Actions、只读私有制品凭据、DMG/ZIP/EXE 和依赖验证、Tag Releases、发布后同步中英文官网并核对线上链接、安装边界 | `.github/workflows/`, `script/`, `agent/distribution/` |
| `adb-memory-performance-controls` | 内存与后台性能控制 | active | 设备发现和 DAL Shell 后台执行与超时、性能采样 worker、日志/终端与 PID 进程、可见性轮询、截图保存背压、SQLite 展示索引及原生 Texture 帧门控 | `core/dal/`, `core/performance/`, `core/logcat/`, `core/terminal/`, `core/apps/`, `features/ios/`, `features/screenshot/`, `macos/Runner/` |
| `adb-screenshot-image-editing` | 截图图片编辑 | active | 右上角编辑入口、形状/画笔/马赛克与遮盖、撤销重做、原图坐标、PNG 合成、会话互斥与资源释放 | `features/screenshot/` |
| [adb-mirror-guides](adb-mirror-guides.md) | 投屏调试图层 | active | 电脑触点、指针轨迹、三端控件边界快照与跨窗口设置 | `features/control/guides/`, `app/settings/` |
| `adb-mirror-whiteboard` | 投屏白板本地标注 | active | 录屏下方的画笔入口、六色色盘与选中标记、撤销/清空、Texture 透明画布、设备输入阻断、窗口生命周期及回归边界 | `app/window/mirror/`, `features/control/` |
| `adb-settings-manual-removal` | 设置页说明书入口移除 | active | 记录设置页“软件说明书”入口、弹框和专用文案的移除范围及回归验证 | `features/overview/`, `features/widgets/`, `app/l10n/` |
| `adb-settings-organization` | 设置分类导航与全局搜索 | active | 常规设置与投屏设置下拉框宽度与箭头对齐、宽屏分类侧栏、窄屏横向滚动 Tab 的首尾边距与选中线位置、标题栏右侧直接跨分类搜索、多词/按键定位、公共导航样式与搜索框圆角、快捷键外置分组标题、按键右对齐与投屏说明单行布局、下拉菜单边缘对齐与按钮水波纹圆角、窄窗口与设置保存回归边界 | `features/overview/settings/`, `features/overview/`, `app/l10n/` |
| [adb-macos-virtual-microphone](adb-macos-virtual-microphone.md) | 手机麦克风扩展 | Android RAW 采集、macOS 内嵌 HAL 驱动安装、更新与卸载、按 UID 识别、[驱动未就绪时的共享开关提示与恢复步骤](adb-macos-virtual-microphone.md#已安装但无法开启共享)、共享与监听互斥、断线和回归验证 | `macos/Microphone/`, `lib/core/virtual_microphone/`, `rust/device_bridge/` |
| `adb-macos-feature-authorization` | macOS 功能入口授权 | active | 电脑扩展页管理摄像头安装、更新与批准，登录项在开机自启行处理。包含回焦状态刷新与授权验证边界 | `core/virtual_camera/`, `app/settings/`, `features/overview/settings/`, `macos/Runner/` |
| `adb-svg-assets` | SVG 与位图资源加载 | active | 本地 SVG/PNG 公共组件、平台 Logo 的尺寸/明暗适配、服务菜单/诊断/无线连接/版本详情复用、品牌图片与错误回退 | `app/widget/`, `features/developer/`, `features/devices/`, `features/overview/` |
| `adb-ui-theme-system` | UI Theme 统一机制 | active | 统一品牌色、Light/Dark 语义色、边框、搜索框与 Tab 共用圆角及顶部轻提示，记录概览电量与 Root 灰色标记、投屏快捷操作图标回退及静态提示清理、轻提示 Overlay 清理与回归，并明确固定业务色和 Painter 注入边界 | `app/theme/`, `app/widget/`, `app/window/`, `features/` |
| `adb-theme-color-settings` | 全局主题色设置与交互高亮 | active | 六种主色选择、默认绿色兼容、持久化、跨窗口同步、各页面按钮/开关/选中态、画质预设与 Chip 配色、MCP 平台接入/安全/Tools 开关样式统一与筛选、投屏接收开关、侧栏服务圆点与 MCP 运行徽章、全页面操作/收藏/版本选中/投屏控制配色巡检、运行徽章对比度、Painter 选区注入、语义色回退、中英文搜索与动态换色回归边界 | `app/theme/`, `app/settings/`, `app/window/`, `features/` |
| `adb-local-diagnostic-logs` | 控制台与本地诊断日志 | active | 运行异常采集、关键日志筛选、跨窗口汇总、滚动文件、本地日志导出、工具栏图标交互统一与搜索自适应布局及验证边界 | `core/logging/`, `app/window/console/`, `features/developer/` |
| `adb-github-feedback` | GitHub Issues 意见反馈 | active | 设置页标题与正文编辑、环境信息快照、分类草稿保留、长正文复制兜底、网页模板及验证边界 | `features/feedback/`, `core/process/`, `.github/ISSUE_TEMPLATE/` |
| `adb-local-apk-inspector` | macOS Android 安装包分析与安装 | active | Finder 空格预览 APK、APK/APKS/AAB/XAPK 文件关联与离线分析、Protobuf 模块/分包清单、签名信息、APK 安装队列、临时目录回收与回归边界 | `core/apk/`, `features/apk/`, `app/window/apk/`, `rust/apk_inspector/` |
| `adb-unified-app-detail-view` | 应用详情统一展示模型与 UI | active | 记录本地 APK 与已安装应用如何转换为统一 `AppDetailViewData`，并复用分栏、概要底色、刷新图标、版本格式和系统版本文案 | `app/widget/`, `features/apk/`, `features/apps/` |
| `adb-terminal-pty` | 终端 PTY 与 root 提示符 | active | 记录 Android 真实 shell 回显与 root 提示符、HarmonyOS 本地 `$` 输入提示符、流式换行处理与回归边界 | `core/terminal/`, `features/terminal/` |
| `adb-remote-controller` | Android 与 HarmonyOS 共用遥控器 | active | 记录四方向扇区交互、中心 OK、ADB/HDC 键码路由及验证边界 | `features/widgets/`, `features/control/`, `core/device_actions/` |
| `adb-app-permissions` | 应用权限分类与批量撤销 | active | 记录动态 / 静态 / 未知权限分类、当前用户隔离、批量撤销与回读结果、共享面板及回归验证 | `core/apps/`, `features/apps/` |
| `adb-apps-context-menu` | 应用单项右键菜单 | active | Android 列表/网格的 13 项右键操作、顶部单项工具栏移除、目标应用与批量勾选隔离、断线和重复操作拦截及验证边界 | `features/apps/`, `test/` |
| [adb-app-data-progress](adb-app-data-progress.md) | Android 应用数据备份与恢复进度 | active | 应用右键、详情页和投屏快捷操作共用进度弹窗，记录 `.ab`、`run-as` 与 Root 的进度来源、字节统计、失败回退和真机验收范围 | `core/apps/`, `features/apps/`, `app/window/mirror/` |
| `adb-app-native-library-copy` | 应用原生库名称复制 | active | 记录应用详情原生库 Tab 的 `.so` 库名 Clipboard 复制、统一反馈与原生库规则拆分边界 | `features/apps/` |
| `adb-app-default-icons` | 应用图标缺失时的平台回退 | active | 记录应用与进程真实图标优先、文件缺失或损坏时按 Android/HarmonyOS 展示本地默认资源，以及资源来源和验证边界 | `features/apps/`, `features/processes/`, `assets/brand/` |
| `adb-harmony-app-analysis` | HarmonyOS 已安装应用独立分析 | active | 记录 HDC `bm dump` 能力探测、独立的开发厂商与开发者/组织字段、HarmonyOS 专属详情页、失败不跳转和 Android 链路隔离 | `core/apps/`, `features/apps/` |
| `adb-app-signature-details` | 应用签名证书详情 | active | 记录已安装应用当前/历史 signer、X.509 证书字段、MD5/SHA-1/SHA-256 指纹及 Android Helper DEX 数据链路 | `core/apps/`, `features/apps/`, `tool/android_helper/` |
| `adb-usage-companion` | 手机使用统计、位置记录与 ADB 历史同步 | active | 可见授权、系统统计口径、位置前台服务、手机离线库、分页游标与 SQLite 事务、内嵌地图底图、图标复用及验证边界 | `core/usage/`, `features/apps/`, `tool/usage_companion/` |
| `adb-device-rust-sessions` | 屏幕投屏、摄像头、麦克风与手机剪贴板 Rust 底座 | active | scrcpy-server 5.1 版本管理与回归、屏幕投屏、VideoToolbox 硬解、AudioQueue 自恢复、音频断流有限重试、无线积压降分辨率/码率、触控注入、摄像头、麦克风与剪贴板 Rust 底座 | `core/scrcpy/`, `features/apps/`, `rust/device_bridge/` |
| `adb-device-rust-sessions-test` | Rust 设备会话回归验证 | active | 自动验证结果、平台门槛、生成视频帧解码与真机回归清单 | `test/`, `rust/device_bridge/` |
| `adb-embedded-camera` | 内嵌摄像头预览与拍照 | active | scrcpy camera 参数、独立会话/端口、原生 Texture 复用、单摄与双摄按镜头方向旋转 90°、按预览方向保存 JPEG、手动启停及销毁回收、macOS 限制与回归边界 | `core/scrcpy/`, `features/apps/`, `macos/Runner/`, `rust/device_bridge/` |
| `adb-virtual-camera` | macOS 系统摄像头 | experimental | 单个 AnyDeck.app 的签名与安装。菜单栏可开关共享、查看和切换手机及镜头。私下取景与会议共享按镜头记忆旋转，系统扩展四种方向逐像素验证，腾讯会议曾确认实体手机后置实景 | `core/virtual_camera/`, `app/window/virtual_camera_tray_menu.dart`, `macos/Runner/VirtualCamera/`, `macos/AnyDeckCameraExtension/` |
| `adb-cert-management` | 证书管理机制 | active | 记录用户证书与系统证书（Root 权限，包含 Android 10+ 内存挂载与 Conscrypt APEX 挂载）的导入机制与 adb 命令设计 | `control/` (控制面板) |
| `adb-emulator-management` | 模拟器启动诊断与配置详情 | active | 记录设备管理直接启动已确认的 Android AVD、三平台侧栏运行圆点与动态数量提示、进入页面时按运行实例选择平台、启动诊断、ADB 授权与离线状态、定向重连/关闭、冷启动与 SDK 环境、标题工具栏、复用系统版本平台 Tab 与选中白底、三平台搜索框与设备搜索框等高、Android 表格六列随窗口缩放、详情及中英文配置搜索、空态 IDE 探测与创建指引，以及独立 HarmonyOS Emulator CLI 的实例发现和启停 | `core/emulator/`, `core/providers/`, `features/devices/`, `features/overview/` |
| `adb-desktop-platform-chrome` | 跨平台桌面窗口与工作区 UI | active | macOS 原生按钮避让、Windows 主窗口标题栏、Linux 原生装饰、子窗口标题同步、主窗口导航实色分区与独立分隔线、公共主题表面与宿主验证边界 | `app/window/`, `features/overview/`, `linux/runner/` |
| `adb-desktop-window-shortcuts` | 桌面窗口与软件快捷键 | active | macOS 全局唤起主窗口、统一按键录入、自由修饰键、跨组冲突与旧键释放、持久化广播、子窗口转发、隐藏路由焦点隔离、点击投屏画面后的快捷键与弹窗隔离、退出确认与 macOS 菜单边界 | `app/shortcuts/`, `app/settings/`, `app/window/`, `app/router/`, `features/overview/` |
| `adb-desktop-window-shortcuts` | 桌面窗口与软件快捷键 | active | macOS 全局唤起主窗口、统一按键录入、自由修饰键、跨组冲突与旧键释放、持久化广播、子窗口转发、隐藏路由焦点隔离、失焦响应、退出确认与 macOS 菜单边界 | `app/shortcuts/`, `app/settings/`, `app/window/`, `app/router/`, `features/overview/` |
| [adb-device-tabs](adb-device-tabs.md) | 手机管理标签页排序与显隐 | active | 侧栏拖动与右键管理、设置页三平台独立布局、最少一个显示项、排序恢复、离线回退及重连验证 | `features/overview/`, `features/devices/`, `app/l10n/` |
| `adb-tabs-features-principles` | 各 Tab 功能与实现原理指南 | active | 记录设备侧栏 Tab 顺序、概览顶部摘要窄窗双列布局、平台字段分流、Samsung One UI 属性解析与未知系统兜底、产品名称与型号独立展示、折叠机内外屏分辨率、电量/充电状态、内存占用与容量卡布局，以及 Android 控制页的操作分组、宽窄窗口排版与投屏共用的前台窗口组件名、鸿蒙应用右键清除缓存、鸿蒙文件页单一路径导航、日志紧凑视图时间配色、终端、三平台应用与进程列表边距、鸿蒙进程 CPU/内存采样及进程操作、网页调试、布局分析、性能监控、网络/端口转发等 Tab 的功能设计与底层原理 | `dashboard/` (主面板各 Tab) |
| `adb-forward-port-mapping` | Android/HarmonyOS 正向端口转发 | active | 记录网络页正向规则的用途、ADB/HDC 命令、列表过滤、端口校验及验证边界 | `core/network/`, `core/providers/`, `features/network/` |
| `adb-wifi-connection-principles` | ADB 无线调试连接与断开原理 | active | 记录 ADB Server Socket 订阅与退出回收、多窗口快照、后台降频、TLS 优先、传统 TCP 兼容、统一 mDNS、设备身份校验、按设备自动重连、注册表订阅与断开或删除时撤销重连授权、Mac 唤醒与网络恢复、诊断统计和手动连接指南 | `core/adb/wireless/`, `core/providers/`, `features/devices/` |
| [hdc-lan-device-sharing](hdc-lan-device-sharing.md) | 局域网鸿蒙设备共享 | experimental | USB fport、无线 HDC、TLS 分享码、接收端系统 tconn、物理身份复核、自动准备、历史重连和真机验收范围 | `core/device_share/`, `core/harmony/`, `features/devices/` |
| `adb-lan-device-sharing` | 局域网 Android 单设备共享 | experimental | 固定 transport 的 ADB Bridge、共享弹窗行内错误与设备卡片、历史重连与 UDP 定位、私有规则、30 分钟/1 小时/永久、指定 Wi-Fi 自动准备、断开隐藏、慢 OPEN/WRTE 隔离、概览去重复采集、视频输出预读聚合、投屏恢复、ABB 上传聚合、源端关闭分类与旧快照保护、Forward/Reverse 与真机边界 | `core/device_share/`, `core/device_info/`, `core/providers/`, `core/network/`, `core/scrcpy/`, `features/devices/` |
| `hdc-wireless-debugging` | HarmonyOS HDC 无线调试增强 | active | 记录身份绑定历史、配对弹窗 USB 选中值与刷新、USB/TCP 双通道按 SN 或 UDID 合并、在线 WLAN IP 低频刷新与缓存回写、USB 授权自动建链、按设备退避、HDC 广播换址与 Mac 唤醒恢复、Remote HDC Server 与开发板 UART 边界 | `core/harmony/wireless/`, `core/providers/`, `features/devices/` |
| `hdc-harmony-overview-hardware-network` | 鸿蒙设备概览硬件与网络信息 | active | 记录 HDC 读取当前 SSID、精确型号处理器映射和内核版本解析及回退边界 | `core/harmony/`, `core/providers/`, `features/overview/` |
| `devices_manager` | 设备唯一标识判断机制 | active | 记录设备发现/连接命名约定、DiscoveredDevice.id 命令路由、ADB transport 变化发布、共享离线通道隐藏、HDC 每 2 秒自动检测及查询互斥/销毁边界、在线状态过滤、ADB/HDC 同地址优先级、hardware serial 多连接合并、Android AVD 端口去重和连接历史、Android 与 HarmonyOS 模拟器标签、鸿蒙模拟器离线标识恢复，以及 iOS 列表型号/版本与离线缓存 | `dashboard/devices/` (设备控制行) |
| `adb-mirror-window-launcher-script` | 投屏子窗口启动文件生成脚本 | active | 记录 `script/generate_mirror_window_launcher.sh` 如何复用 `multi_window <windowId> <json>` 参数生成可执行启动文件 | `script/`, `app/window/mirror/` |
| `adb-mirror-window-behavior` | 投屏独立窗口行为机制 | active | 记录 [macOS Debug 投屏窗口启动](adb-mirror-window-behavior.md#macos-debug-投屏窗口启动)、投屏窗口设备名称优先级、比例适配与内外屏切换保持画面长边、横竖屏无断流渲染、Android USB/TCP/TLS 断线恢复与事件驱动优选、当前投屏通道标签与重连提示样式、设备信息悬浮层与计时 Tooltip、[免安装输入法同步开关、电脑中文选词与手机粘贴](adb-mirror-window-behavior.md#投屏中使用电脑中文输入法)、手机剪贴板入口、单 App 工具栏规则，以及 HarmonyOS 主屏尺寸解析兼容与 HDC 控制映射 | `app/window/mirror/`, `features/control/`, `core/scrcpy/`, `rust/device_bridge/`, `core/harmony/` |
| `adb-foldable-screen-switching` | 折叠屏内外屏切换 | active | 控制页独立切屏与投屏窗口协作、运行时双向布局与权限探测、自动/手动图标和提示、设备侧请求所有权及心跳清理、录屏/息屏互斥、Samsung 和 ColorOS 物理屏地址、荣耀仅列主屏的布局、ADB PTY 会话、双向切屏与断连验证边界 | `core/foldable/`, `features/control/`, `app/window/mirror/`, `tool/foldable_screen_helper/` |
| `adb-fusion-app-mirroring` | Android 融合投屏 | active | Android 14+ 默认开关、App 副屏与主屏路由、标题栏 App 图标点击与加载反馈、手机操作占位与恢复、窗口与音频复用、动态尺寸及 DPI、荣耀内外屏 DPI 隔离与关闭还原、图库缩放过渡和真机回归边界 | `features/apps/`, `app/window/mirror/`, `core/scrcpy/` |
| `ios投屏控制` | iOS 投屏控制方案与 PoC | active | macOS/iPhone 6s 原生 USB Texture + WDA、iOS 15.8.x 镜像兼容与签名回读、USB/AirPlay 共用投屏窗口与来源标识、USB 播放音量与 WDA 按键分流、窗口比例贴合、部署探针及真机验收边界 | `core/ios/`, `core/airplay/`, `app/window/mirror/`, `macos/Runner/`, `script/` |
| `ios-mirror-principles` | iOS 投屏与设备管理机制 | active | 记录 go-ios 集成、USB/Network 连接类型与旧 Rust 库兼容、纯 Wi-Fi 离线宽限与通知冷却、设备列表与设备墙的纯 Wi-Fi AirPlay 投屏引导、概览读取与型号规格边界、USB 投屏、USB 与 AirPlay 录屏状态及计时、截图 Tunnel 按需启动与镜像恢复、进程应用关联、扩展宿主 Bundle ID、多窗口及验证边界 | `core/ios/`, `features/ios/`, `features/overview/`, `app/window/mirror/` |
| `ios-airplay-server-architecture` | iOS AirPlay 实验性接收端与连接故障 | experimental | UxPlay/FairPlay 实验接入、VideoToolbox 首帧与重连、AudioQueue 持续静音恢复、后台启停和原子打包；真机音频已完成定向验收 | `core/airplay/`, `rust/device_bridge/src/airplay/` |
| `ios-airplay-video-playback` | AirPlay 视频媒体播放窗口 | experimental | 镜像/视频按类型开窗、首帧前镜像状态与失败重试、独立视频播放器；iPhone 6s 镜像实测通过，B 站视频无线投放待验收 | `core/airplay/`, `macos/Runner/`, `rust/device_bridge/` |
| [adb-dlna-video-receiver](adb-dlna-video-receiver.md) | 视频 App 通过 DLNA 投到 macOS | experimental | SSDP 多网卡路由地址选择、UPnP 控制端口与 XML 报文长度兼容、AVPlayer 与 libmpv DASH 回退、虎牙直播子窗口握手超时恢复、窗口置顶、失焦隐藏标题栏开关、标题居中与窄窗口尾部省略、标题栏播放与静音控制、Space / M 快捷键与悬停提示、手机状态同步、接收端名称热更新及真机验收边界 | `core/dlna/`, `features/receivers/`, `app/window/dlna/`, `macos/Runner/` |
| `adb-cast-receiver-dashboard` | AirPlay 与 DLNA 投屏接收统一入口 | active | 记录左侧投屏接收一级 Route、协议 Card 双列等高与名称区对齐、单列自然高度、启停与名称管理、状态复用及回归边界 | `app/router/`, `features/receivers/`, `features/overview/` |
| `adb-cast-receiver-naming` | 局域网投屏接收端名称 | active | 登录用户名与协议短名、旧自动名迁移、自定义保留、接收页与设置页统一显示实际广播名、重名提示与 4 位短码升级、Bonjour 和 DLNA 冲突检测、跨窗口同步和独立 UDN 验证边界 | `core/receiver/`, `core/airplay/`, `app/settings/`, `features/receivers/`, `core/dlna/`, `rust/device_bridge/` |
| `ios-process-management` | iOS 进程表格与生命周期管理 | active | 全进程查询、应用归属筛选、图标缓存、3 秒轮询、未知性能指标、PID 身份回读及取消隔离 | `core/ios/`, `features/ios/` |
| `ios-apps-management` | iOS 应用筛选、收藏与图标管理 | active | Android 风格工具栏与表格、分类/拼音筛选、持久化收藏、字母索引、设备隔离、图标 helper 取消与验证边界 | `core/ios/`, `features/ios/`, `assets/ios/` |
| `ios-feature-parity` | iOS 布局、网页调试、录屏与 MCP 对齐 | active | WDA point 与截图像素换算、Safari Develop 入口、USB 原生录屏、MCP 平台路由和无真机回归边界 | `core/ios/`, `core/mcp/`, `features/screenshot/`, `features/ios/`, `macos/Runner/` |
| `adb-app-window-run-config-script` | App 子窗口 Run Configuration 生成脚本 | active | 记录 `script/generate_app_window_run_configs.sh` 如何生成模拟器管理窗口和控制台窗口的 IDE Flutter 运行入口 | `script/`, `.idea/runConfigurations/`, `app/window/` |
| `adb-flutter-ide-configuration` | Flutter IDE 配置修复 | active | Dart SDK library、主模块宏、主窗口与不含 Share Core 的 Debug 入口、依赖复用、私有组件清理、项目模型缓存与配置恢复回归 | `script/configure_flutter_ide.py`, `.idea/`, `test/script/` |
| `adb-macos-icon-assets` | macOS 图标资源机制 | active | 记录 Dock 图标、Flutter App logo、菜单栏 template icon 的资源边界和生成命令 | `assets/brand/`, `macos/Runner/Assets.xcassets/` |
| `adb-dashboard-device-identity` | Dashboard 设备身份入口 | active | 记录 App 万能控制台副文案与 Logo 居中、设备管理与模拟器列表同级入口、启动默认仅显示在线设备、设备列表统计标签与自适应搜索筛选栏、操作列按钮圆角矩形水波纹、图标内边距及编辑图标主题色、设备列表商品名补查、别名与型号回退、设备行 IP、品牌 Logo 圆角、左侧导航 App/设备身份切换、品牌优先与制造商兜底、三星与新旧版 ColorOS 商品名、四列摘要布局与侧栏同步、Android 真机按硬件序列号共享品牌和商品名、概览缓存兼容、宽窄侧栏返回设备管理入口、设备与导航图标尺寸及 Material 绘制层级 | `features/overview/`, `features/devices/`, `core/device_info/` |
| `adb-device-context-menu` | 设备列表常用操作右键菜单 | active | 菜单中性背景与行高亮、截图保存及剪贴板、Android/HarmonyOS 单设备录屏计时与自动保存、设备墙和列表录制标识、投屏与工具 Route、三平台能力及离线/重复操作拦截 | `features/devices/`, `features/control/`, `core/scrcpy/`, `test/` |
| `adb-main-window-routing` | 主窗口层级路由 | active | 记录 Splash StartupGate、顶层 Route、设备工具 slug、应用详情嵌套路由、隐藏 Navigator 焦点隔离及 Route 与 Riverpod 的职责边界 | `app/router/`, `features/overview/`, `features/apps/`, `features/devices/` |
| `adb-main-window-navigation` | 主窗口导航、帮助中心、底部控制台与系统版本 | active | macOS 窗口小于 1000 px 时全局和设备工作台自动切换顶部导航并隐藏侧栏开关、顶部设备标签拖窗且禁止排序、统一背景与状态记忆、AnyDeck 在线帮助入口与中英文文案、侧栏页面选中与服务运行标记分离、主题色状态圆点、侧边栏底部控制台、可调高度日志面板、系统版本 Route、三平台正式版与预览版、SDK 和占比采样口径、资料自适应分栏与换行、移除独立模拟器管理窗口和原生菜单入口、验证与人工边界 | `features/overview/`, `features/console/`, `app/window/`, `app/router/` |
| `adb-device-root-status` | Dashboard 手机 Root 状态标识 | active | 记录主页 Root 标识、检测链路、未知状态与控制 Tab 按钮移除 | `features/overview/`, `features/control/`, `core/providers/` |
| `adb-macos-signature-policy` | macOS 签名与 system policy 修复机制 | active | 记录 `FlutterMacOS.framework` 被 dyld system policy 拒绝加载时的签名、provenance/quarantine 排查与自动修复脚本 | `macos/`, `script/` |
| `adb-ai-mcp-server-architecture` | AI MCP 服务架构与集成机制 | active | 记录三平台 MCP 入口、Streamable HTTP 与兼容 SSE、独立 Token、平台及设备双重校验、Android 双开应用发现与启动、HDC/iOS 工具、图像与结构化结果、高危防护、启停串行、凭据迁移异常、调用审计及详情、最近200条脱敏历史恢复、iPhone 真机验收及开发者镜像绝对缓存 | `core/mcp/`, `core/ios/`, `features/mcp/` |
| `adb-screenshot-layout-merge` | 截图录屏与布局分析合并机制 | active | 记录左侧入口收拢（Tab 8 归一化到 9）、顶部工具栏动态开关、底部缩放与图片信息栏、节点树与属性局部工具、三栏展开、共享画布坐标映射、原子化并发刷新、5 阶段录屏互斥机制与折叠屏截图自动选择 ON 内置物理屏 | `features/screenshot/`, `features/overview/`, `core/adb/` |
| `adb-connection-notifications-message-forwarding` | 多平台设备连接通知与 Android 消息转发 | active | 记录 macOS UNUserNotificationCenter 原生通知与手机 App 图标附件、窗口聚焦、首次授权、设备注册表连接防抖、Android Companion NotificationListenerService 过滤与有界队列、ADB ContentProvider 轮询、SQLite 来源映射和增量刷新、多设备来源标签与名称快照、原始来源点击定位及切换隔离、Tab 15 消息列表 | `core/notifications/`, `features/messages/`, `tool/usage_companion/` |
| `adb-cross-channel-package-cache` | Wi-Fi 与 USB 双通道应用缓存共享机制 | active | 记录 Canonical Serial 规范序列号统一寻址、内存缓存同步直出、多通道 fallback 回退、本地图标目录复用以及 USB 刚插入时的通道就绪防抖与数据保护机制 | `core/apps/`, `core/providers/` |
| `adb-apps-batch-management` | 应用多选与批量管理机制 | active | 记录应用列表/网格多选状态维持、全选/反选/部分选联动、批量导出包、批量卸载、批量清除数据、批量冻结/解冻的工具栏交互、底层 ADB/HDC 命令机制与进度弹窗设计 | `features/apps/`, `core/apps/` |
| `adb-dashboard-header-bar-unification` | 仪表盘一级模块标题与页面样式统一机制 | active | 记录设备管理、模拟器管理、AI MCP、设置的顶部标题栏组件统一收口（DashboardHeaderBar）、72px 最小高度与 28px 内边距对齐、设备页恢复公共标题栏、刷新图文描边按钮、窄屏避让与跨页几何回归、窗口拖拽及页面滚动布局一致性设计 | `features/widgets/`, `features/overview/`, `features/devices/`, `features/mcp/` |
| `hdc-harmony-feature-parity` | HarmonyOS 功能对齐与真机边界 | experimental | 性能 Tab、控制快捷操作的 HDC 实测，以及音频、摄像头、麦克风与跨应用消息的设备侧权限和工具链边界 | `core/harmony/`, `features/control/`, `features/performance/` |
| `huawei-share-core-integration` | Huawei Share 私有核心接入 | experimental | 启动默认关闭文件互传、华为分享长期身份与限制可见模式真机验证、Debug/Release 自动打包与六成员严格制品校验、原子增量安装、发现端口共享与启动失败提示、真实就绪状态、私有制品固定版本与 SHA-256、默认 LAN 协商/有界回退、P2P入口收起与底层实现保留、2 秒来件确认兜底与真实 LAN 收件、DFile末块填充与短写边界修复、两台AnyDeck电脑LAN互传协商与双向回归、设置持久化/跨窗及 busy 门控、BLE 认证后切手机 WLAN/TCP 数据通道、匿名 stdin 凭据、Wi-Fi 恢复/定位与 Keychain 边界、恢复期 flock 互斥与精确 sibling helper 保留、1 GiB限制放开与数值溢出保护、固定高度发现舞台/紧凑头像/同机跨协议合并/品牌头像与电脑平板手机角标/无协议标签与名称换行/批次状态与扫描波纹、手机版本要求、连续批次队列与真实进度、记录/通知/目录设置及离线与真机验收边界 | `lib/core/nearby_share/`, `script/`, `macos/Runner.xcodeproj/` |
| `adb-workspace-prototype` | 小米 17 工作台交互原型 | experimental | 14 张本地原生截图、12 个工作台入口、应用详情十类标签、原型结构、模拟边界与验证记录 | `prototype/interactive/` |
| `adb-core-tool-path-settings` | 核心依赖路径与目录操作设置 | active | ADB/HDC/go-ios 等 CLI 路径持久化、分类顶部的黄色路径生效提示条、实际执行、macOS 原生目录终端与其他平台终端绑定、启动快照与跨窗口同步、权限校验、环境缺失黄色标识、单工具重新检测、各工具缺失的功能影响与目录操作禁用及回归边界 | `core/process/`, `app/settings/`, `features/overview/settings/` |

## 新增知识库规则

产品体验修复记录：[AnyDeck 产品体验问题修复](adb-product-review-fixes.md)，按 AD 编号记录实现、测试和未验收范围；AD-010 同时记录设备列表备注列隐藏与备注功能保留。

每次新增的需求或重大功能迭代，在开发完成后均必须将其技术设计、关键实现与命令机制以知识文档的形式沉淀在 `agent/knowledge/` 目录下，并在此索引中进行登记。
