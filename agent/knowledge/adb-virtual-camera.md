# AnyDeck macOS 系统摄像头

## 实现状态与范围

2026-11-07 新增实验性系统摄像头链路。2026-11-14 已完成开发团队签名、嵌套验签、安装及系统扩展激活；**Zoom / FaceTime 连续可辨识画面仍未通过验收**。能够构建、系统中出现摄像头名字、显示占位画面，都不能代替真实视频验收。

- 宿主门槛：macOS 13+；设备门槛：Android 12 / API 31+，沿用已授权的 ADB 连接。
- 输出名称：`AnyDeck Camera`。首版格式固定为 1280×720、BGRA、30 fps。
- 只提供视频；会议软件继续使用其选择的 Mac、耳机或外接麦克风。
- 独立的手机镜头采集由跨 Flutter Engine 的原生租约管理。设置页的私下预览独占所选手机；开启共享会先释放它，再从系统输出读取画面。多个视频应用可以同时读取已共享的输出。
- 此功能不依赖屏幕投屏窗口，不会把手机屏幕画面送入会议。

## 用户入口与生命周期

从「应用程序」打开带摄像头扩展安装权限的 AnyDeck，再进入「设置 → 电脑扩展 → 手机摄像头扩展」。系统扩展可在没有连接手机时安装和更新。macOS 在「相机扩展」中列出提交登记的应用名称，其下显示设备名 AnyDeck Camera。

1. 点击安装摄像头扩展，按 macOS 提示批准；等待批准时在当前控件点击「打开系统设置」，不重复提交安装。只有系统实际发现 AnyDeck Camera 后才视为可用，安装请求完成和系统设备就绪分别判断。授权跳转与状态回读见 [macOS 功能入口授权](adb-macos-feature-authorization.md)。
2. 在「来源设备」选择在线 Android 手机和前置或后置镜头。共享关闭时点击「开始取景」可私下查看画面，此时只在本机格式化手机帧，不打开系统写端，且无需安装扩展。取景中切换镜头会先归还上一个镜头。
3. 打开「提供给 Mac 应用」后，已展开的预览切换到 AnyDeck Camera 的实际 source。设置预览和会议应用都能触发手机采集。两者均关闭时，已启用的共享等待下一个读端。会议应用可自行对收到的画面添加镜像或特效。
4. 关闭取景或离开设置会释放本页的私下采集或系统读端。离开设置也会停止麦克风采集和监听。已启用的共享继续由原生服务管理。设备预览与拍照位于「设备 → 控制 → 摄像头」。
5. 关闭共享、卸载扩展、退出 AnyDeck、设备或视频流异常时回收会话。最后一个消费者停止后有 2 秒宽限，避免摄像头选择器造成频繁重启。

从 macOS 菜单栏左击或右击 AnyDeck 图标可开启或关闭共享。开关下方显示「手机型号 · 前置镜头 / 后置镜头」，同型号手机追加连接标识以便区分。展开来源子菜单可选择在线 Android 手机和镜头。共享关闭时只更新当前进程内的选择，点击开启才交接私下预览。共享期间选择新来源会直接切换，专用摄像头图标的提示和菜单首行也显示当前来源。

菜单展开和执行操作时回读原生状态，复用设置页进行中的查询。设置页查看另一台手机时，菜单仍控制当前共享的手机。点击前重新核对连接和共享状态，原手机掉线后仍可关闭共享。菜单关闭后由页面订阅决定是否继续轮询。

私下取景和共享取景的画面下方都有「左转 90°」和「右转 90°」。方向按设备连接标识、前后镜头分别保存在本机，初始为 0°。用户可以先调正再共享，也可以在会议取流期间继续调整。关闭预览、切回同一镜头或重启应用后会沿用已保存的方向。

UI 每秒查询一次原生状态，单次超时 5 秒；查询不执行 ADB 命令。页面销毁会取消查询计时器与等待，但不会发送共享停止命令。迟到查询通过 revision 隔离，不能覆盖用户更新的状态。

## 视频与控制链路

```text
Android scrcpy-server 4.0 摄像头 H.264
→ ADB forward / Rust 独立会话
→ VideoToolbox / CVPixelBuffer（IOSurface）
→ Swift VirtualCameraFrameFormatter / CMSampleBuffer
→ CoreMediaIO sink queue
→ Camera Extension consumeSampleBuffer
→ source send / Zoom、FaceTime 等客户端
```

| 模块 | 职责 |
| --- | --- |
| `lib/core/virtual_camera/` | MethodChannel 状态、启用配置、可取消轮询与系统预览纹理租约 |
| `lib/features/control/widgets/virtual_camera_controls.dart` | 安装、停用、镜头选择与共享开关 |
| `lib/features/control/controller/virtual_camera_source.dart` | 共享设置和菜单栏的设备选择、镜头朝向与预览交接 |
| `lib/app/window/virtual_camera_tray_menu.dart` | 主托盘的摄像头开关、来源子菜单及操作前复核 |
| `settings_camera_preview.dart` | 手动打开或关闭取景、模式交接、按原始宽高比显示整帧 |
| `lib/core/scrcpy/embedded_camera_backend.dart` | 本地预览的 acquire/release 原生租约，阻止跨窗口镜头抢占 |
| `macos/Runner/VirtualCamera/VirtualCameraPlugin.swift` | 所有 Flutter Engine 的统一入口与退出清理 |
| `VirtualCameraCoordinator.swift` | 用户启用与下游需求状态机、有限重试、旧会话退出等待 |
| `VirtualCameraRustSession.swift` | 复用 Rust C ABI 采集、状态、帧数与像素接口 |
| `VirtualCameraRotations.swift` / `VirtualCameraFrameFormatter.swift` | 本机保存镜头方向，先旋转原始像素，再等比留边并生成带 host clock 时间戳的帧 |
| `VirtualCameraPreviewSource.swift` / `VirtualCameraPreviewTextures.swift` | 同进程共享一个 CMIO 读端，各窗口显示最新系统帧；私下取景复用写端的像素格式化器 |
| `VirtualCameraSink.swift` | 按设备 UUID 与固定 stream 名称发现 source/sink，读取需求，向有界队列供帧 |
| `VirtualCameraActivation.swift` / `VirtualCameraMenu.swift` | 系统激活回调与菜单栏操作 |
| `macos/AnyDeckCameraExtension/` | Provider、Device、source/sink、帧校验和过期帧清理 |
| `macos/CameraShared/VirtualCameraContract.swift` | 主应用与扩展共用标识、视频格式及需求属性 |

主程序先确认用户启用，再读取 source stream 自定义属性 `4cc_dmnd_glob_0000`；当前通过 NSString `"0"` / `"1"` 表示是否存在下游需求，不把 sink 写入者计为会议消费者。设备、source、sink UUID 保持稳定，升级不能随意更换。

Host 通过 `CMIOStreamCopyBufferQueue` 注册队列回调后启动 sink。传入空回调会注销注册，系统可能返回 `noErr` 和空队列。启动失败会撤销注册，正常关闭时先停止流、释放队列中的剩余帧，再注销回调。面板收到 `virtualCameraQueueFailed` 后会提示关闭并重新开启「提供给 Mac 应用」。

腾讯会议打开 source 后，如果写端被拒绝，只能收到深灰占位帧。本机旧扩展在 `CMIODeviceStartStream` 返回 `-4`，当时手机采集尚未开始。扩展使用 CMIO 提供的客户端 PID，通过 Security.framework 验证运行中宿主的应用标识和开发团队，再授予该客户端独占写入权限。第 2 版验证需要访问宿主文件，在扩展沙箱内失败。第 3 版使用 `kSecGuestAttributeDynamicCode` 查询进程签名。ad-hoc 主应用会在开启共享前提示使用团队签名包。

本机升级时还遇到 macOS 已登记扩展、CMIO 设备一直没有出现的情况。系统日志显示新服务注册与旧服务退出重叠。此时可在电脑扩展页卸载摄像头扩展，再安装并按系统提示批准。

帧数未变化时跳过转换。方向为 0°、尺寸与 BGRA 格式匹配且源帧带 IOSurface 时直接包装现有像素。其余情况通过 Core Image 按所选方向旋转原图，再按比例居中到 1280×720 的黑底上。旋转从下一帧生效，Rust 会话和 CMIO 连接继续使用；设置中的共享预览直接读取系统输出。转换池限制最多 6 个缓冲。Extension 声明的 sink 队列深度为 2，Host 按 CMIO 返回的实际容量判断满队列并丢帧。Extension 只保留最近一帧，格式不匹配或无 IOSurface 的帧不接受，超过 1 秒没有新帧改用占位画面。

采集/供帧状态由原生串行队列独占访问。需求探测间隔 0.5 秒，采集时调度 30 fps；启动首帧等待最多 75 秒，运行后超过 3 秒无新帧视为失败。失败后间隔 3 秒有限重试，最多 3 次；切换镜头或重启共享重置重试计数。先停止旧 Rust 会话，等待其清理完成或达到 65 秒上限后释放，防止切换过程中两路竞争摄像头。

## 安装、签名与打包

Extension 默认 bundle ID 为 `com.github.anydeck.camera-extension`，随 Runner 嵌入：

```text
AnyDeck.app/Contents/Library/SystemExtensions/
  com.github.anydeck.camera-extension.systemextension
```

- 签名构建使用 `CameraDebugProfile.entitlements` / `CameraRelease.entitlements`，包含 `com.apple.developer.system-extension.install` 与 `com.apple.security.application-groups`；不改变主应用现有非 sandbox 配置。
- 主应用与 Extension 共用 `ANYDECK_CAMERA_ENTITLEMENTS_PREFIX`，默认均为空：主应用使用原有 entitlements，Extension 使用仅含 App Sandbox 的 `Extension.entitlements`，两者保留 ad-hoc 签名。设置 `ANYDECK_CAMERA_ENTITLEMENTS_PREFIX=Camera` 时，主应用使用 `CameraDebugProfile.entitlements` / `CameraRelease.entitlements`，Extension 使用原有 `CameraExtension.entitlements`；由用户提供 `DEVELOPMENT_TEAM`、`CODE_SIGN_IDENTITY` 与对应 provisioning，不自动选择本机其它组织证书。
- Extension 使用 App Sandbox，App Group 为 `group.com.github.anydeck.camera`，Mach service 为 `group.com.github.anydeck.camera.service`。
- 使用系统摄像头需要有效的开发团队、签名和 provisioning。可以在本机配置文件中指定团队，也可使用一次性的 Xcode 构建参数。
- 用户从 `/Applications/AnyDeck.app` 发起激活请求，按系统要求由管理员批准。系统返回需要重启时，UI 保留该状态，不把旧版本可见设备当成新版本激活成功。
- `CODE_SIGNING_ALLOWED=NO` 仅用于构建验证，生成的包不表示能被系统批准或发布；签名和公证应在交付流程中另行验证。

### 签名团队与扩展标识（2026-11-14）

实际签名构建确认，免费 Personal Team 会被 Xcode 拒绝：`Personal development teams ... do not support the System Extension capability`。必须使用支持该能力的 Apple Developer 团队。证书显示名称括号中的标识不一定是 Team ID，应该核对证书 subject 的 `OU` 或 Xcode 的团队信息；不能只凭已有 Apple Development 证书判断能否激活。

若默认扩展 ID 无法注册，可以在构建时指定 `ANYDECK_CAMERA_EXTENSION_BUNDLE_ID`。该参数同步控制扩展的 Bundle ID、`.systemextension` 文件名、嵌入路径和主应用 Info.plist 中的 `AnyDeckCameraExtensionBundleIdentifier`；激活与停用请求读取同一配置。默认 ID、摄像头设备 UUID、stream 名称、主应用签名 ID 及 App Group 不变。已安装扩展后应固定使用选定 ID，后续升级不能随意切换；不同 ID 不属于同一扩展的版本替换。

### 日常构建同一个 AnyDeck.app

在有摄像头开发证书和 profile 的 Mac 上，把以下设置写入 `macos/Runner/Configs/CameraSigning.local.xcconfig`。填写自己的 Team ID 和已登记的扩展标识。Git 忽略这个文件，Debug、Profile 和 Release 都会读取它。

```xcconfig
DEVELOPMENT_TEAM = YOUR_TEAM_ID
CODE_SIGN_IDENTITY = Apple Development
ANYDECK_CAMERA_ENTITLEMENTS_PREFIX = Camera
ANYDECK_CAMERA_EXTENSION_BUNDLE_ID = com.example.anydeck.camera-extension
```

```bash
./script/build_macos.sh
```

生成的 `Products/AnyDeck.app` 已嵌入摄像头扩展。退出旧版后用它更新 `/Applications/AnyDeck.app`。打包脚本在复制前后验证团队签名和嵌套组件。没有个人配置的检出会生成 ad-hoc 包。看到“缺少开发团队签名”时，先核对正在运行的应用路径、主程序的 TeamIdentifier 和已启用扩展的登记来源。来源已是标准应用时，可以将历史测试宿主移入废纸篓。

首次准备开发 profile 时，也可使用以下 Xcode 命令单次传入配置。

```bash
xcodebuild -workspace macos/Runner.xcworkspace -scheme Runner \
  -configuration Debug -derivedDataPath /tmp/anydeck-camera-signed \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
  ANYDECK_CAMERA_ENTITLEMENTS_PREFIX=Camera \
  ANYDECK_CAMERA_EXTENSION_BUNDLE_ID=com.example.anydeck.camera-extension \
  DEVELOPMENT_TEAM=YOUR_TEAM_ID CODE_SIGN_IDENTITY='Apple Development' build
```

`-allowProvisioningDeviceRegistration` 会把当前 Mac 登记到所选团队用于开发 profile。完成构建后可核对嵌套签名、profile、安装权限、实际系统激活版本以及视频应用收到的画面。

依据：[Apple Camera Extension 配置与激活](https://developer.apple.com/documentation/coremediaio/creating-a-camera-extension-with-core-media-i-o)、[System Extension 安装要求](https://developer.apple.com/documentation/systemextensions/installing-system-extensions-and-drivers)。

本轮验收记录：

- 使用独立扩展 ID `com.github.anydeck.camera-extension.dev` 的完整 Debug 签名构建通过，主应用与扩展均嵌入 macOS profile；`codesign --verify --deep --strict` 通过。
- 从 `/Applications/AnyDeck.app` 发起激活并完成本机管理员认证后，`systemextensionsctl list` 确认扩展版本 `1.0/1` 为 `activated enabled`，扩展进程已运行。
- 原生生命周期、像素和激活契约测试通过；8 项签名回归通过，包含真实构建后的默认/自定义扩展文件名、宿主 Bundle 配置读取。另解析 Xcode build manifest 核对 Embed Copy 的输入与输出，避免仅修改产品名称而仍引用旧包名。
- Android 本地前后镜头可进入预览；前置原始像素探针收到约 30 fps、1280×960 BGRA / IOSurface 帧，但亮度接近黑色。仅有帧数与噪声变化不足以证明可辨识真实画面；仍需手机解锁并置于明亮场景后完成会议应用验证。
- Zoom 官方客户端已安装。系统扩展成功激活后桌面锁屏，尚未完成 Zoom / FaceTime 的取流及画面验收；不据此标为完整可用。

### 普通构建签名失败修复（2026-11-07）

原配置仅让主应用按前缀切换 entitlements，Extension 的 Debug / Release / Profile 始终使用含 App Group 的权限文件，继承项目的 `CODE_SIGN_IDENTITY=-` 后触发 `has entitlements that require signing with a development certificate`。修复后 Extension 同步按前缀选取权限，不需要全局关闭 `CODE_SIGNING_ALLOWED`。

| 构建模式 | 主应用权限 | Extension 权限 | 使用边界 |
| --- | --- | --- | --- |
| 默认本地构建 | 原有调试/发布权限 | App Sandbox | 用于普通调试与本地打包，不能激活系统摄像头扩展 |
| `ANYDECK_CAMERA_ENTITLEMENTS_PREFIX=Camera` | 扩展安装权限与 App Group | App Sandbox 与同一 App Group | 仍需有效开发团队、证书与 provisioning，才能继续验证激活 |

`Embed Native Dylibs` 阶段设置 `alwaysOutOfDate=1`，明确每次执行，由 Cargo 判断 Rust 源码是否需要增量编译，避免漏掉源码或架构变化，并消除未声明 outputs 的构建警告。

修复仅涉及 Xcode 构建权限选择和脚本阶段调度；不新增依赖、运行时采集任务或跨窗口状态。后续回归应确认普通 Debug 能构建，以及正式签名后的安装权限和主应用/Extension App Group 一致；真实扩展激活仍按下方验收表执行。

## 自动验证与实际验收

2026-12-09 菜单栏回归覆盖左右键展开、按菜单 ID 分发开关和镜头选择、重名手机、断线及私下取景交接。Flutter 通过模拟原生通道验证，另用 AppKit 菜单核对前后镜头的标题、提示、勾选和操作。安装的签名版在「电脑扩展」中识别到两台在线 Android 手机，选中 SM F9710 后置镜头，系统扩展已就绪，共享关闭。

2026-12-07 的首轮排查验证了旧代码注册队列时会拿到空值。修正回调后，连续两轮从测试写入队列读回首帧，像素和时间戳均匹配。随后在腾讯会议运行时定位到真实写端启动返回 `-4`，同团队签名的测试宿主也在旧扩展上复现了拒绝。

电脑扩展迁移通过 96 项 Flutter 专项测试和 8 项签名配置检查。原生回归覆盖队列注册与拒绝后的释放、帧时效、前后镜头 JPEG 和激活状态。可在已安装并批准扩展、摄像头空闲时，显式设置 `TEST_RUNNER_ANYDECK_CAMERA_LIVE_TEST=1`，用同团队签名的 Xcode RunnerTests 运行 `testInstalledCameraDeliversChangingFrames`。该用例通过真实 CMIO 写端发送两种不同颜色，并在系统读端逐次比对像素。

开发签名的 `1.0/3` 扩展通过两轮系统读端测试，每轮依次收到两种指定颜色。2026-12-07 在未入会的腾讯会议视频设置中选择 AnyDeck Camera，已签名的 AnyDeck 宿主从实体手机后置镜头送帧。15 秒内系统读端收到 449 帧，使用者在腾讯会议窗口确认看到了手机实景。测试结束后关闭共享。前置镜头和其他会议应用的实景需独立核验。

设置取景的专项测试使用四角颜色不同的合成图。签名测试宿主将 360×640 和 1280×540 两种输入分别送入私下预览和已安装的系统扩展；两种输入的 1280×720 输出均逐行比较了所有可见像素。关闭写端后，设置读端收到系统待机帧。单独检查了横竖方向、左右镜像、黑边和原尺寸输入。这组验证不使用手机摄像头。

2026-12-09 的旋转回归先在私下取景中左转，再通过实际共享协调器向已安装扩展送入合成帧。横图、竖图各测试 0°、90°、180°、270°，8 组系统读回画面均与私下预览逐像素一致，期间只启动一次采集会话。另用四角像素及边缘像素独立核对转向、比例和留边。本次验收范围截至 macOS 系统摄像头输出。

同日将签名版安装到 `/Applications/AnyDeck.app`。系统对旧开发包的同版本更新保留原登记来源。通过系统扩展 API 注销旧登记、从标准位置重新激活后，启用项的来源与所属应用均为标准 AnyDeck。页面分别显示系统登记与视频共享状态。ad-hoc 宿主会提示打开签名版，并隐藏无法执行的管理操作。

2026-12-09 发现标准位置被新的 ad-hoc Release 覆盖。配置本机团队并从常规打包入口重建后，Release 主应用与内嵌扩展的签名和权限验证通过。移走独立测试宿主后，以实际安装的 `/Applications/AnyDeck.app` 作为 XCTest 宿主，连续两种合成颜色均从系统读端成功读回。正常打开应用并选择在线手机后，「提供给 Mac 应用」可操作，页面显示扩展已就绪。

初版 Flutter 回归共通过 23 项用例，包含原预览 9 项、系统摄像头状态 4 项、UI/本地化 7 项、跨窗口租约 3 项。覆盖显式启用、交接失败不启动、重复点击、迟到状态隔离、关闭弹窗持续共享、Android 版本门控、中英/明暗/小窗口、租约拒绝及启动取消。定向静态分析无问题。

```bash
flutter test --no-pub test/virtual_camera_test.dart \
  test/virtual_camera_tray_menu_test.dart test/window_shortcut_settings_test.dart \
  test/settings_camera_preview_test.dart \
  test/virtual_camera_widget_test.dart \
  test/virtual_camera_preview_lease_test.dart test/camera_preview_test.dart
bash script/test_virtual_camera_native.sh
python3 -m unittest discover -s test/script -p test_camera_extension_signing.py -v
```

初版原生回归使用合成像素和假会话验证格式、帧过期、消费者生命周期及资源释放，8 项 Host 检查和 Extension 校验通过。完整 Runner Debug 使用 `CODE_SIGNING_ALLOWED=NO` 构建通过。上述检查不启动 AnyDeck、不安装扩展、不访问真实镜头。

签名回归 3 项测试通过：通过 Xcode 解析 Debug / Release / Profile 的主应用与 Extension 配置，校验默认权限不含 App Group / 安装权限，Camera 模式保留完整权限；另在临时目录以默认 ad-hoc 签名单独构建 Extension，并使用 `codesign --verify --strict` 验证，防止只做全局禁签构建而遗漏本次错误。现有 macOS App policy 与 Rust 构建范围回归各 1 项通过，Xcode 工程和 entitlements 的 `plutil -lint` 通过。未启动 AnyDeck，也未重新验证完整 Runner 构建或真实摄像头激活。

本次全量 `flutter analyze --no-pub` 无 error，但因 38 项现有 warning / info 返回非零；这些报告均位于与 HEAD 一致的 Dart 文件中，本次不改动相关代码。

仍需完成以下实际验收，全部通过后再把此能力标为已验证：

| 场景 | 验收条件 |
| --- | --- |
| 签名与首次安装 | 主应用、Extension 签名与权限有效；管理员批准后 `systemextensionsctl list` 显示 activated/enabled；记录实际激活版本 |
| 扩展升级 | 包内版本、系统激活版本及重启后版本一致；拒绝批准或待重启时状态正确 |
| 首帧与连续画面 | QuickTime、FaceTime、Zoom 选中后出现手机实时镜头；移动镜头确认持续更新，不能用占位帧判成功 |
| 前后镜头 | 在电脑扩展设置及菜单栏切换，核对比例、方向、首帧和会话数量 |
| 窗口生命周期 | 离开电脑扩展设置、隐藏主窗口后会议仍有画面。通过菜单栏停止或退出 AnyDeck 后手机释放摄像头 |
| 多客户端 | 两个视频应用同时使用时都有画面；关闭一个不停止另一个，全部关闭后释放镜头 |
| 本地预览互斥 | 当前窗口或其它窗口已有预览时按约定交接或明确拒绝；失败后能重新使用 |
| 断线与占用 | 拔线、Wi-Fi 断开、镜头被手机 App 占用时明确失败/占位，不停留敏感旧帧；重连后可重新开启 |
| 长时间稳定性 | USB、Wi-Fi 分别运行至少 10 分钟，检查真实帧率/端到端延迟、内存是否持续增长及退出后的会话/端口残留 |
| 原功能回归 | 屏幕投屏、应用融合投屏、本地前后/双摄预览和麦克风监听仍能按原方式启停 |
