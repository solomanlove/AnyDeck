# 视频 App 通过 DLNA 投到 macOS

## 目标与入口

- macOS 主窗口左侧进入“投屏接收”，在 DLNA 视频 Card 中启停接收服务；各平台中支持 DLNA 的视频 App 与电脑处于同一局域网时，可选择 `AnyDeck-DLNA`。
- “设置 → 投屏设置 → DLNA 投屏名称”可以修改视频 App 投屏列表中的接收端名称；空白名称恢复为本机默认 `AnyDeck-电脑名称-DLNA`，名称缺失或检测到重名时使用稳定短码。
- 只接收视频媒体地址与播放控制，不采集投放设备屏幕，也不影响现有 scrcpy / AirPlay 会话。
- AVPlayer 继续播放 MP4 与 HLS；新增内置 libmpv 回退窗口处理非 DRM DASH（独立音视频分片）及 AVPlayer 无法打开的媒体。平台特定鉴权、DRM 与弹幕仍不在通用 DLNA 能力内。

## 数据与控制链路

1. `lib/core/dlna/dlna_renderer_service.dart` 绑定 SSDP UDP `1900`，发布 `MediaRenderer:1`，并在收到 `M-SEARCH` 后回复设备描述地址。
2. 同一服务在固定 TCP `18583` 端口提供设备描述、`AVTransport`、`RenderingControl`、`ConnectionManager` 的 SCPD 与 SOAP 接口，避免手机缓存重启前的随机端口。
   `device.xml` 的 `URLBase` 保留请求中的主机名或 IP，端口使用接收连接的本地端口。各服务的相对路径均以此地址解析。
3. Android 控制端下发 `SetAVTransportURI` / `Play` / `Pause` / `Stop` / `Seek`。MP4/HLS 由 macOS `AVPlayer` 获取；`.mpd` 或媒体元数据标记为 `application/dash+xml` 时直接交给 libmpv，AVPlayer 失败时也自动回退一次。
4. `macos/Runner/DlnaPlayerBridgeService.swift` 通过 `any_deck/dlna_player` MethodChannel 接收播放命令，使用 `AVPlayerLayer` 在独立 macOS 窗口显示；视频保持原比例时，窗口与播放层以黑色填充留白。
5. libmpv 通过 `media_kit`、`media_kit_video` 和随包内置的 `media_kit_libs_macos_video` 在独立 Flutter 子窗口播放；URL 只经窗口 MethodChannel 传递，不放入启动参数或日志。播放、暂停、跳转、音量、静音、进度和关闭控制都由主窗口的 DLNA 服务路由。
6. 关闭播放窗口会停止播放器并通知 Dart；关闭 DLNA 接收开关会发送 SSDP `byebye`、释放 UDP/TCP 端口、清空订阅及两种播放器。
- 同一投屏会话切换视频时，`SetAVTransportURI` 只清空旧媒体，AVPlayer 与 libmpv 窗口保留原尺寸并显示加载状态；新视频首帧出现后隐藏加载层。抖音切视频可能先发送 `Stop`，接收端等待 5 秒：期间收到新的 `SetAVTransportURI` / `Play` 就取消关窗，超时才关闭窗口并清除媒体会话。用户主动关闭窗口立即结束当前会话；再次投屏需重新下发媒体地址。AVPlayer 与 libmpv 相互切换时会在新窗口可见后隐藏旧窗口，跨播放器不复用同一个原生窗口。
- 视频窗口可手动切换置顶：AVPlayer 与 libmpv 共用 macOS 标题栏右侧的 16pt 图钉样式，libmpv 不再在视频画面上叠加大按钮；点击只改变当前窗口的 `floating` / `normal` 层级，不改变 DLNA 播放状态。置顶状态经主窗口服务在两种播放器间传递，切换媒体时沿用，关闭窗口或结束会话后恢复默认不置顶。图钉 Tooltip 复用现有中英文文案，并由主窗口在语言变化时同步到两种播放窗口；libmpv 子窗口用 `any_deck/window` 更新标题栏，用 `any_deck/dlna_pin_events` 接收原生图钉点击。
- 视频窗口标题栏跟随主程序的 Light/Dark/System 模式：主窗口设置加载及切换时，经播放器通道同步到 DLNA 和 AirPlay 的 AVPlayer 原生窗口；libmpv 子窗口沿用设置广播，再通过 `any_deck/window` 设置自身 `NSWindow.appearance`。System 模式清除窗口覆盖，由 macOS 决定。视频画面、加载层及比例留白继续保持黑底。
- libmpv 子窗口结束播放时先解除关闭拦截，再调用 `windowManager.close()` 关闭当前窗口；macOS 版 `window_manager.destroy()` 会执行 `NSApp.terminate()`，不能用于子窗口清理。
- `RenderingControl` 的音量与静音由原生播放器分别保存；取消静音不会把先前音量重置为 100%，换片源后仍使用当前音量与静音状态。

## 名称设置与热更新

- `AppSettings.dlnaServerName` 初始化后默认 `AnyDeck-电脑名称-DLNA`，使用 SharedPreferences 键 `settings.dlnaServerName` 持久化，并沿用设置广播同步到其他窗口。读取旧固定默认值时自动迁移，用户自定义名称保留。设置页与 iOS AirPlay 名称共用接收端名称编辑组件；动态默认值、稳定短码和每台电脑独立 UDN 参见[局域网投屏接收端命名](adb-cast-receiver-naming.md)。
- 主窗口的 `DlnaRendererService.setServerName` 更新设备描述中的 `<friendlyName>`；XML 文本经转义，`UDN` 与 TCP `18583` 保持稳定。服务运行时发送 SSDP `byebye` 再发送 `alive`，不调用 `stop()`，因此不主动关闭正在播放的视频。
- 工具栏启用服务前读取当前设置，启动提示使用实际名称；macOS 原生播放器标题也通过 `setTitle` MethodChannel 更新。手机端可能缓存设备描述，需要重新搜索设备列表才能看到新名称。

## 协议与系统边界

- SSDP 使用 multicast `239.255.255.250:1900`，需要手机和电脑之间允许局域网发现与访问；不同 VLAN、访客 Wi-Fi、AP isolation 或 macOS 防火墙均可能阻断发现。
- 设备描述和 SOAP 使用 HTTP；`Info.plist` 中的 `NSAllowsArbitraryLoadsForMedia` 仅为 AVFoundation 媒体请求放开 ATS，普通网络请求不随之放开。该配置在 App Store 审核时需要说明用途。
- 服务没有增加 ADB 命令或后台进程；主窗口作为唯一 DLNA 服务 owner，名称设置沿用现有跨 Isolate 广播。
- `GetProtocolInfo` 与连接事件现在声明 MP4、HLS 和 `application/dash+xml`；子窗口用 `any_deck/dlna_fallback_events` 把关闭/失败状态回传主窗口。AVPlayer 首帧 15 秒未就绪时回退；原生失败日志只记录错误域、错误码和 HTTP 状态码，不记录签名 URL。
- libmpv 增加 macOS 包体和播放器内存开销；仅在 DASH 或 AVPlayer 失败时创建子窗口，关闭后释放 Player。设备端实际下发的 URL、鉴权和 DRM 仍决定能否播放，不能据此承诺与电视完全一致。
- 通用 DLNA 能否被 B 站特定版本识别，以及 B 站下发的 URL 能否由两种播放器播放，必须以真实 Android 手机与真实视频验证。成功编译和本地 DASH 样本验证不能证明具体受限视频可播。

## 黑屏排查记录

- 真机复现显示设备可发现、原生窗口黑屏。主窗口日志发现 `GetPositionInfo` 在原生通道返回整数零时抛出 `int` 到 `double` 的类型转换错误；现已按 `num` 接收后转为 `double`。
- 本地 H.264/AAC MP4 用支持 HTTP Range 的服务器测试时，原生窗口可播放且进度递增；不支持 Range 的简单 HTTP 服务器触发 `Operation Stopped`，因此接收端不能只凭 `PlayResponse` 判定视频播放成功。
- 重启进程可能让手机继续使用旧的随机 HTTP 端口。现将设备名称改为 `AnyDeck DLNA`、变更 UDN，并固定 HTTP 端口 `18583`。保留 SOAP 动作和 AVPlayer 错误日志，供真机复测定位媒体源问题；日志不记录完整媒体 URL 或签名查询参数。
- 新版在电脑上已监听 UDP `1900` 和 TCP `18583`，设备描述返回 `AnyDeck DLNA`。最初复测没有收到播放命令，原因是换用 `192.168.31.54` 的手机后，B 站投屏页仍显示旧会话；从该手机返回视频页并重新发起投屏后，接收端收到 `SetAVTransportURI` / `Play`，原生窗口出现实际 B 站视频画面。`GetPositionInfo` 两次读取分别为 `00:00:25` 与 `00:00:30`，时长 `00:27:43`，确认播放进度持续增长。
- 后续复测时手机投屏页虽勾选 `AnyDeck DLNA`，进度却停在 `00:00/00:00`；电脑端仍监听 UDP `1900`、TCP `18583`，设备描述正常，SOAP `GetTransportInfo` 返回 `NO_MEDIA_PRESENT`，`GetPositionInfo` 返回时长与进度 `00:00:00`。此时没有可播放媒体，因此播放器窗口不会出现；仍需通过实时请求日志区分手机未发 `SetAVTransportURI` 与请求被拒绝等情况。
- 2026-10-24 的另一次 B 站操作日志确认接收端在同一秒收到 `SetAVTransportURI` 和 `Play`，但仅记录了媒体域名，没有该媒体的格式、HTTP 响应或首帧状态，不能再将那一次无窗口归因于手机没发命令。新增的 AVPlayer 错误域/HTTP 状态及首帧超时日志用于复测区分。
- 同一视频切到别的视频后再投，旧实现可能在 `SetAVTransportURI` 等待旧窗口停止时就收到 `Play`，导致 `Play` 读取上一条地址。现先记录新地址和 generation，再串行清理旧播放器；`Play` 等待清理完成。原生 AVPlayer 失败事件携带 generation，旧媒体的迟到错误不会触发新媒体的 libmpv 回退。日志只记录 generation，不记录签名 URL。
- 2026-10-24 08:10 的现有运行进程记录到 B 站 `SetAVTransportURI`、`Play`、`Seek`，随后手机发来 `Stop`；用户反馈视频 A → B → A 后没有播放窗口且手机可以本地操作。`Stop` 之后日志只有设备发现请求，没有第二次 `SetAVTransportURI` / `Play`。这一次无窗口直接对应手机未下发新的播放命令，接收端没有可打开的新媒体；需要在 B 站投屏页断开后重新选设备确认其会话恢复路径。该进程在修复前启动，不能用来验证切源竞态修复。
- 用户在 B 站断开并重选同一设备后仍无窗口，接收端日志没有新的 SOAP 请求。手机通过 ADB 执行到电脑 `192.168.31.12:18583/device.xml` 的 HTTP GET 得到 `200 OK`，说明该时刻手机到接收端的 TCP 路径可达；仍需与爱奇艺等 App 对照，区分 B 站会话行为与接收端兼容性。
- 同一手机的抖音可以发现设备并读取 `device.xml`，选中设备后同样没有发 `SetAVTransportURI` 或 `Play`。随后对仍在运行的 AnyDeck 进程用本地 MP4 手动发送标准 SOAP `SetAVTransportURI` / `Play`，两次请求均返回 200；AVPlayer 通过 HTTP Range 读取媒体，`GetPositionInfo` 显示时长 30 秒、进度 11 秒。测试结束发送 `Stop` 并关闭临时 HTTP 服务器。这证明该进程在上一轮手机 `Stop` 后仍能接收控制并实际播放；手机 App 未下发播放动作是本轮无窗口的直接原因，但 App 为什么不下发仍需查其投屏会话或设备兼容条件。
- 2026-10-24 19:33 从 `25113PN0EC`（`192.168.31.128`）重试抖音时，手机 Logcat 的 `BDDLNASourceWrapper.detect` 报 `SocketTimeoutException`：它连接 `10.190.1.229:18583` 超时。该地址属于电脑的 `utun5` VPN，电脑 Wi-Fi `en0` 为 `192.168.31.12`，路由到手机走 `en0`。旧 SSDP 实现对所有 IPv4 网卡逐个回复 `LOCATION` 并逐个广播，导致手机选中无法访问的 VPN 地址；这解释了为何发现设备后没有进一步的 SOAP 播放命令。现按 macOS 路由选择对应网卡地址，单次 M-SEARCH 仅回复一个 `LOCATION`，组播广播也只公布组播出接口地址；地址缓存 30 秒且最多 32 条，停止服务时清空。20:06 真机复测确认 SSDP 公布 Wi-Fi 地址，并收到后续 SOAP 命令。
- 2026-10-24 晚间复测：修复 SSDP 地址后，抖音下发 `SetAVTransportURI` / `Play`，电脑视频持续播放，但手机停在“设备连接中”，持续轮询 `GetTransportInfo`，没有发送暂停或快进。接收端当时的 SOAP 响应为 `Transfer-Encoding: chunked`、无 `Content-Length`，且 AVTransport SCPD 将状态参数错误关联到普通字符串变量，`GetMediaInfo` 也丢弃发送端 metadata。现按 AVTransport:1 规范关联状态变量、保存并回读 `CurrentURIMetaData`，SOAP 响应按 UTF-8 字节长度写入 `Content-Length`。只修正 SCPD 与 metadata 后，手机仍显示连接中；再加入 `Content-Length` 的 Debug 构建后，`25113PN0EC` 显示绿色 `AnyDeck DLNA` 和实际播放进度，暂停按钮使接收端状态变成 `PAUSED_PLAYBACK`，快进按钮下发 `Seek`。这是本机真机结果，单轮验证不能排除手机缓存或视频差异对恢复的影响。
- 2026-10-25 鸿蒙 NEXT `nova 12 Ultra` 的 B 站真机复现：手机发送 `SetAVTransportURI` 后仅轮询 `GetTransportInfo` / `GetPositionInfo`，不发送 `Play`，因此接收端一直保持 `STOPPED` 且无窗口；其 SOAP `User-Agent` 为 `Linux/3.0.0 UPnP/1.0 Platinum/1.0.5.13`。同一投屏会话手动补发标准 `Play` 后，AVPlayer 首帧超时并切到 libmpv，电脑出现 B 站实际画面，手机进度从 `00:00/00:00` 恢复正常。现仅对该 Platinum 控制端在设置新媒体后首次查询播放状态时补发一次内部 `Play`；显式 `Play`、`Pause`、`Stop`、换源及结束会话均取消待补发状态，不记录带签名的媒体 URL。
- 2026-10-25 `Stop` 后出现 Flutter `Lost connection to device`：这条提示指调试器与 macOS App 进程失联，不是 Android 手机断连。系统日志显示 AnyDeck 走 `NSApplication terminate:` 正常退出，且没有对应崩溃报告；源码确认 libmpv 子窗口的 `dlnaStop` 清理曾调用 `windowManager.destroy()`，其 macOS 实现直接调用 `NSApp.terminate()`。现改为只关闭当前窗口；尚需在 libmpv 实际播放后由手机结束投屏，确认主窗口和 DLNA 服务继续运行。

## B 站手机端能力边界

- `192.168.31.54` 的 B 站投屏页在选择 `AnyDeck DLNA` 后，弹幕开关标注“官投专享”；倍速菜单中除 `1.0X` 外的选项也标注“官方投屏专享”；清晰度菜单中的 `1080P` 标注同样限制，`720P` 与 `360P` 可选。这是本次手机界面观察结果，不能把这些官方投屏功能算作通用 DLNA 已支持。
- 上述页面重启电脑 App 后仍显示旧会话且进度为 `00:00`，不代表接收端已在播放。需要返回视频页重新选择设备，并以电脑端实际窗口、声音和进度作为验收依据。
- 用户确认按“通用 DLNA 不显示弹幕并在产品中明确说明”验收；设置页 DLNA 名称说明和启动提示均使用与视频 App 无关的文案，不把弹幕列为可用能力。

## 已执行验证

- `flutter analyze --no-pub lib/core/dlna lib/features/dlna`：通过。
- `flutter test --no-pub test/core/dlna/dlna_protocol_test.dart test/core/dlna/dlna_player_bridge_test.dart`：6 项通过。
- `flutter build macos --debug --no-pub`：通过；已启动 Debug App 并验证 SSDP / HTTP 监听、设备描述及 B 站真机视频播放。声音、暂停、跳转与停止尚未逐项验收。
- 名称与控制增量：定向 `flutter analyze --no-pub` 通过；设置、名称编辑 Widget、协议、原生通道和 SOAP 控制共 13 项 `flutter test --no-pub` 通过；`flutter build macos --debug --no-pub` 通过。SOAP 集成测试覆盖运行时改名、设备描述、播放、暂停、继续、跳转、停止、音量与静音。该测试使用原生播放器 MethodChannel mock，不等同于听到真实声音或看到真机控制后的播放窗口变化。
- 运行中的 AnyDeck 已占用固定端口 `18583`，再次并行执行 SOAP 集成测试会因端口占用失败；这是测试环境冲突，不是断言失败。其余 10 项定向测试、定向分析、`git diff --check` 和包含黑色留白改动的 macOS Debug 构建通过；最新留白颜色及声音、控制仍待实机验收。
- DASH 回退增量：定向 `flutter analyze --no-pub` 通过；4 个 DLNA 测试文件共 9 项通过，SOAP 集成测试改用临时 HTTP 端口且不广播 SSDP，可与运行中的 AnyDeck 并行。`flutter build macos --debug --no-pub` 通过；随包 libmpv 对本地 HTTP MPD 成功读取音视频 `.m4s` 分片，播放进度超过 0.5 秒。尚未运行新构建进行 Flutter 子窗口和 B 站真机验收。
- 切源竞态增量：定向分析通过；SOAP 集成测试加入旧窗口停止期间立即收到新 `Play`，以及视频 A → B → A 的地址断言，测试通过；macOS Debug 构建通过。新构建的 B 站真机复测仍需运行中的 App 重启后进行。
- SSDP 多网卡修复：用模拟 `route -n get` 的单测确认 `en0` 的 `192.168.31.12` 优先于 `utun5` 的 `10.190.1.229`，无可用路由时不公布错误地址；DLNA 定向分析和相关测试通过。同时有 Wi-Fi 与 VPN 的 macOS 上已重启 AnyDeck，抖音重选设备后收到正确 `LOCATION` 和后续 SOAP 命令。
- 抖音控制状态兼容：AVTransport SCPD 与 metadata 回读的定向分析、SOAP 测试通过；SOAP 响应增加 `Content-Length` 后，定向测试验证不再使用 chunked 传输，macOS Debug 构建通过。`25113PN0EC` 真机显示已连接和进度，发送了 `Pause` 与 `Seek`；暂停后接收端 `GetTransportInfo` 返回 `PAUSED_PLAYBACK`。不同视频连续切换时，个别视频出现加载提示和进度归零，仍需单独检查媒体 URL 与播放器错误，不能据此断定所有视频均可播。
- 连续切视频窗口生命周期：DLNA 定向分析、11 项测试及 macOS Debug 构建通过；SOAP 测试确认 `Stop` 后窗口先保留、短时间内切源取消延迟关窗、等待期结束后清除会话且可重新投屏。`25113PN0EC` 抖音真机上下切视频后，新旧视频均在 macOS 的同一 `AnyDeck DLNA` 窗口 ID `25519` 播放；手机点“结束投屏”后该窗口关闭，DLNA 服务仍监听。加载层瞬间画面、手动关窗及结束后的手机重新选择设备尚未逐项目视验证；如果 App 超过 5 秒才下发新媒体，仍会按结束投屏关闭窗口。
- 鸿蒙 B 站状态轮询兼容：定向 `flutter analyze --no-pub`、SOAP 控制测试和 macOS Debug 构建通过。重启新构建后，同一台 `nova 12 Ultra` 的 B 站发送 `SetAVTransportURI`，约 2 秒后首次 `GetTransportInfo` 触发内部播放；电脑窗口实际出画面，手机显示 `20:46` 时长和持续变化的进度。手机暂停和继续分别到达 `Pause` / `Play`，均由新构建处理。本次视频由 AVPlayer 播放；其他视频格式、声音与切换视频仍需各自真机验证。
- 播放窗口置顶增量：`flutter analyze --no-pub lib/core/dlna lib/features/dlna lib/app/window/dlna test/core/dlna/dlna_renderer_control_test.dart` 无问题，`flutter test --no-pub test/core/dlna` 的 11 项测试通过，`flutter build macos --debug --no-pub` 通过；尚未在实际播放窗口点击图钉验证层级与切源后的状态。
- libmpv 关窗修复：定向 `flutter analyze --no-pub lib/app/window/dlna/dlna_player_window_app.dart lib/core/dlna` 无问题，11 项 DLNA 测试及 macOS Debug 构建通过；尚未启动新构建做手机端 `Stop` 后主窗口存活的实际验收。
- 标题栏图钉统一：定向 `flutter analyze --no-pub lib/app/window/dlna test/app/window/dlna/dlna_window_pin_bridge_test.dart` 无问题，窗口通道测试与 11 项 DLNA 测试共 12 项通过，macOS Debug 构建通过；尚未启动新构建目视验收按钮位置、Light/Dark 配色及实际点击置顶。
- 视频标题栏主题同步：Flutter 定向分析与 15 项 DLNA/窗口测试通过；原生 smoke test 验证两类 AVPlayer 窗口在创建前设置 Light、运行中切 Dark、恢复 System，且 MP4/HLS 播放、Seek 与窗口隔离通过；macOS Debug 构建通过。真实主程序内的 Light/Dark/System 目视验收仍需人工执行。

## 真机验收清单

1. 同一 Wi-Fi 下点击 DLNA 图标，在 Android B 站视频页点 `TV`，确认列表可见 `AnyDeck-DLNA`。
2. 选择接收端，确认视频和声音实际播放；分别验证 MP4 与 HLS 来源，以及暂停、继续、进度跳转、音量和停止。
3. 手机切换 Wi-Fi、电脑睡眠/唤醒、断开网络后重新启用，确认服务可重新被发现，无遗留端口占用。
4. 关闭播放器窗口与关闭 DLNA 开关，确认手机端状态更新、电脑停止播放。
5. 验证 macOS Light/Dark 下图标状态与中英文文案；确认 Android scrcpy 与 iOS AirPlay 原有操作不受影响。
6. 用可公开访问的非 DRM DASH MPD 验证 libmpv 子窗口首帧、音画同步、暂停/继续、Seek、音量/静音、关闭与重新投屏；再用此前失败的 B 站视频对照 `AVPlayer failed`、`starting libmpv fallback`、`libmpv first frame rendered` 或脱敏错误日志。验证失败/窗口关闭后没有残留子窗口或播放资源。
7. 分别在 AVPlayer 与 libmpv 播放窗口点击图钉，切换到其他 App 确认置顶，再取消置顶确认恢复；切换视频及播放器验证状态沿用，结束投屏后重新投屏确认默认不置顶。

## 2026-11-08 Android 虎牙 / 央视频失败处理优化

- 用户反馈 Android 虎牙、央视频投屏失败，随后确认 Android 优酷重新投屏成功。现有本地日志 `anydeck_10982_main.log` 在 20:20—20:26 记录虎牙 CDN 媒体先触发 AVPlayer `-11850`，多次 libmpv 成功出帧，也存在回退窗口未就绪和媒体打开失败。不能据此断定所有片源失效，也未取得足以确认央视频根因的独立证据。
- 明确 `.flv` 后缀（忽略大小写、排除 query）或 metadata 包含 `video/x-flv` 的媒体直接交给 libmpv，沿用 DASH 回退路径，省去已知格式不匹配的 AVPlayer 尝试。MP4/HLS 沿用原流程。
- 回退窗口就绪检查由固定 12 次重试改为总计最多 10 秒，通道调用不返回时也受总时限约束；就绪后仍沿用现有首帧超时与失败清理。
- `error` 仅保存服务错误；新增 `playbackError` 保存媒体失败诊断。媒体失败保持接收服务运行，SOAP `GetTransportInfo` 返回 `STOPPED` / `ERROR_OCCURRED`。重新 Play、切源、结束媒体会话或关闭接收服务时清除媒体错误。
- UI 区分“启动失败”和“视频播放失败”，使用 zh/en 简短恢复提示，开关反映真实服务状态；底层诊断保留在控制台，避免直接撑高状态卡片。播放器回退代码按职责拆到 `dlna_renderer_playback.dart`，服务文件保持 500 行以内。
- 回归覆盖：FLV 直接进入 libmpv；回退失败时服务仍监听、错误分离、SOAP 状态正确；换源后清错；就绪延迟/永久未就绪/通道挂起的时限；中英文错误提示与开关状态。未启动桌面 App，本次不能声明虎牙和央视频真机播放已修复。
- 验证结果：`flutter test --no-pub test/core/dlna test/receiver_dashboard_tab_test.dart` 21 项通过；定向 `dart analyze` 无问题；`git diff --check` 通过。最终一次 `flutter analyze --no-pub` 长时间无输出，停止后以定向 `dart analyze` 完成静态检查。

## 2026-11-08 标题栏置顶图标与投屏窗口统一

- `DlnaTitlebarPinControl` 改用 `DlnaPin` / `DlnaPinFilled` 矢量 Template 资源，轮廓来自现有投屏窗口使用的 CupertinoIcons `pin` / `pin_fill`（`0xf76b` / `0xf76c`），替换原 SF Symbols。两种 DLNA 播放窗口均复用此原生控件。
- 资源保持 16pt，沿用未置顶的系统文字色、置顶橙色及原有 Tooltip / 点击回调；PDF 保留矢量，在 Retina 下由 Asset Catalog 渲染，不在播放期间加载字体。
- 导出脚本：`script/generate_dlna_pin_icons.swift`，参数为已安装 `cupertino_icons` 包的 `assets/CupertinoIcons.ttf` 路径和 `macos/Runner/Assets.xcassets`；无额外依赖。
- 验证：Swift 原生 `dlna_titlebar_pin_test.swift` 编译并通过，覆盖两种矢量图标、Template 属性、状态切换、Tooltip 和点击回调；Asset Catalog 经 `actool` 编译通过；Flutter 图钉通道测试 1 项通过；`git diff --check` 通过。未运行 AnyDeck 主程序。

## 2026-11-10 央视频握手失败排查与 XML 长度兼容

- 需求：央视频此前可投屏，当前“央视一套”显示“投放出错”，用户已清除 App 缓存。手机为在线 `ABMK026211003334`，Wi-Fi 地址 `192.168.1.69`；安装包 `com.cctv.yangshipin.app.androidp`，版本 `3.5.7.26115`。不清除用户数据或重新安装 App。
- 证据：运行中 `anydeck_64968_main.log` 的 15:17—15:27 收到该手机的 SSDP、设备/服务描述 GET、ConnectionManager POST 和事件 SUBSCRIBE，未见 `SetAVTransportURI` / `Play`。路由公布电脑 Wi-Fi 地址 `192.168.1.64`。因此本轮失败尚未进入播放器，不能归因为 HLS/FLV 解码、签名过期或 DRM；也不能仅据缺少播放命令确定手机端根因。
- 本机 HTTP 读取确认设备和服务描述返回 200，但使用 `Transfer-Encoding: chunked`。现有 SOAP 已用明确长度兼容部分控制端，描述和 NOTIFY 尚未同步。统一设备描述、三个 SCPD、SOAP 使用 `_writeXml`，按 UTF-8 字节写入 `Content-Length`；NOTIFY 同样使用明确字节长度。此为握手兼容性修补，尚未证明央视频依赖此行为。
- 诊断仅增加 `GetProtocolInfo` 动作名日志，便于区分能力查询与媒体下发，不记录媒体 URL、签名或请求正文。无新依赖、Provider、窗口通道、播放器策略或设备 Shell 执行逻辑。
- 自动回归：新增 `dlna_http_framing_test.dart`，真实 HTTP 连接覆盖四个描述接口、中文名称的 UTF-8 字节长度、无 chunked、订阅后的初始 NOTIFY 与事件正文；修改前两项失败（Content-Length 为 -1），修改后通过。DLNA Core、窗口通道及投屏接收 Dashboard 共 24 项测试通过；定向 `flutter analyze --no-pub lib/core/dlna test/core/dlna/dlna_http_framing_test.dart` 无问题，`git diff --check` 通过。
- 交付验收：现有 AnyDeck 进程仍是修改前的代码，本次未启动、重启或 Hot Reload 主程序。加载新代码后，手机退出当前投屏会话、重选 AnyDeck，再分别验证央视直播与普通点播的媒体下发、首帧和声音；同步对照 `GetProtocolInfo`、`SetAVTransportURI`、`Play`。若仍只读取描述/订阅，继续定位手机会话和内容地址获取，不能宣称问题已修复。其他 DLNA App 需回归发现、播放和结束；scrcpy / AirPlay 路径未修改。

## 2026-11-26 央视频控制请求端口修复

- Android 央视频 `3.5.7.26115` 投放 CCTV-2 时，先通过 TCP `18583` 读取 AnyDeck 设备描述，随后两次向 TCP `80` 发送 `SetAVTransportURI`，均被拒绝。央视频日志中的 `URLBase` 缺少端口。以无端口的 `Host` 请求运行中的 AnyDeck 得到相同结果。
- `URLBase` 现在保留 `Host` 的主机部分并使用本地监听端口。标准客户端提供正确端口时，控制地址与之前一致。请求头缺少端口或携带其他端口时，SCPD、SOAP 和事件订阅的相对路径均解析到实际监听端口。
- 自动回归通过真实 HTTP 连接读取 `device.xml`，解析 `URLBase` 与 `AVTransport` 的 `controlURL`，覆盖标准 `Host`、无端口、不同端口以及主机名。后面三种输入在旧实现中均解析到 `80`。央视频与其他手机 App 在含本次修复的构建上仍需验证实际出画与控制。
- 修复后 DLNA Core、DLNA 窗口通道、AirPlay 视频及投屏接收页共 57 项测试通过。定向静态分析保留 6 条已有 info，无新增提示、警告或错误。

## 2026-12-14 电脑端播放与静音控制

在 macOS「投屏接收」中开启 DLNA，手机投放后可在视频标题栏图钉左侧暂停、继续、静音或取消静音。播放窗口聚焦时，空格键切换播放，`M` 切换静音。取消静音恢复播放器音量，不改变系统音量。直播没有新增时移缓存，恢复位置由片源和播放器决定。

鼠标移入播放或声音图标，标题栏下方立即显示当前可执行操作和快捷键。`DlnaPlaybackButton` 用 `NSTrackingArea` 监听移入和移出，`DlnaPlaybackHint` 使用系统 Tooltip 材质，不拦截鼠标。悬停时临时关闭系统延迟提示，复用已有中英文文案。手机或电脑切换状态时提示同步更新，移出或关窗即清理。

### 控制链路

- [DlnaTitlebarControls.swift](../../macos/Runner/DlnaTitlebarControls.swift) 把按钮排在原有的图钉前面。AVPlayer 和 libmpv 共用控件，AirPlay 保留单独的图钉。AppKit 本地按键监听只处理当前窗口，跳过组合键、长按重复、文本输入和窗口附属弹框，在关窗时移除。
- 窄窗口中系统标题可能与右侧附件重叠。`DlnaWindowTitle` 保留完整的 `NSWindow.title`，在左侧附件内用单行 `NSTextField` 显示。窗口缩放、改名或恢复标题栏时，以窗口水平中点为中心，按红绿灯和播放控件实际位置对称限制标题宽度，两侧至少保留 6 pt 间距。标题超宽时用 `.byTruncatingTail` 在末尾显示省略号，连省略号也放不下时隐藏文字。拉宽后自动恢复，关闭窗口时移除观察器。
- [DlnaPlayerBridgeService](../../macos/Runner/DlnaPlayerBridgeService.swift) 用弱引用关联两个窗口，通过主引擎的 `any_deck/dlna_player` 发送 `playbackAction`，参数为 `action`、`generation`、`fallback`。主窗口通过 `setPlaybackControls` 返回媒体代次、播放器类型、`enabled`、`paused` 和 `muted`。AVPlayer 等首帧就绪后启用按钮。libmpv 沿用 `setDlnaPin` 安装入口和原有播放器通道。
- [DlnaRendererPlayback](../../lib/core/dlna/dlna_renderer_playback.dart) 校验当前媒体和播放器，过滤过期或重复动作。[DlnaRendererControl](../../lib/core/dlna/dlna_renderer_control.dart) 串行处理手机和标题栏的播放、暂停、静音请求。换源与停止使旧操作失效。libmpv 启动期间收到的暂停和静音状态会在首帧后补齐。
- [DlnaRendererService](../../lib/core/dlna/dlna_renderer_service.dart) 通过 `GetTransportInfo`、`GetMute` 和事件订阅提供状态。`RenderingControl` 的 `LastChange` 同时包含 `Volume` 和 `Mute`。手机 App 是否刷新界面取决于它如何处理查询或通知。
- [DlnaRendererPin.setWindowLanguage](../../lib/core/dlna/dlna_renderer_pin.dart) 从中英文资源读取按钮提示、图钉及加载文案。接收页首次加载与主窗口切换语言时均会更新。无新增依赖、后台进程、轮询或 Provider。

### 定向验证与真机边界

```bash
script/flutter.sh test --no-pub test/core/dlna test/app/window/dlna test/core/airplay/airplay_video_player_test.dart test/receiver_dashboard_tab_test.dart
PATH="$PWD/.fvm/flutter_sdk/bin:$PATH" python3 test/native/run_airplay_video_smoke.py
```

- Flutter 63 项通过，其中 [6 项新增测试](../../test/core/dlna/dlna_playback_controls_test.dart) 使用真实本地 HTTP 连接和模拟播放器，覆盖手机与电脑交替控制、静音事件、首帧等待、切源、旧动作隔离与双语提示。改动 Dart 文件定向分析保留 3 条已有 info。
- 原生标题栏和播放器测试通过。使用 AppKit 合成按键与模拟焦点、真实 AVPlayer 和本机 MP4/HLS 样片，验证按钮回调、音量保留、窗口隔离、图钉复用和关窗清理。Flutter 消息由测试替身传递。Swift 编译保留已有的 `errorLog()` 弃用警告。
- 悬停回归使用合成的 AppKit 移入和移出事件，覆盖四种操作提示、中英文切换、鼠标穿透与关窗清理，并在播放 MP4 的 AVPlayer 窗口检查提示可见区域和文字宽度。实际鼠标与 libmpv 视频仍需在主程序中目视确认。
- 标题回归覆盖 166、240、303、452 和 600 pt 窗宽、中英文运行时改名及控件复用。切换焦点或关闭失焦隐藏设置后，检查标题居中且避开两侧按钮。303 pt 宽时，`AnyDeck-MacBook-DLNA` 的标题框位于 90 至 213 pt，播放按钮从 219 pt 开始。实际 AVPlayer 播放样片时缩放与改名通过，libmpv 使用其标题栏安装入口验证布局。
- 需重新构建并重启 AnyDeck 加载 Swift 变更。本次未启动主程序。真机复测时用央视频直播、点播和实际 libmpv 片源，交替从手机和电脑暂停、继续、静音和取消静音，检查实际声音、直播恢复位置及手机状态。切换片源、关闭窗口、切换明暗模式与语言，确认旧窗口失效且 AirPlay 和其他窗口的快捷键不受影响。

## 2026-12-16 视频窗口失焦隐藏标题栏

- macOS「设置 → 投屏接收 → 窗口与控制」默认开启「窗口失焦时隐藏标题栏」。偏好保存在 `settings.hideReceiverTitlebarOnBlur`，通过 `update_receiver_titlebar` 同步 Flutter 窗口，主引擎通过 `any_deck/dlna_player` 的 `setHideTitlebarOnBlur` 更新原生共享设置。与镜像控制栏偏好独立。
- DLNA 的 AVPlayer、libmpv 和 AirPlay 视频窗口共用 `DlnaTitlebarPinControl`，按各自 Key Window 通知收起或恢复系统按钮、标题和附件，失焦隐藏时清除悬停提示。使用 `fullSizeContentView` 配合透明标题栏，按视频区域换算窗口尺寸。恢复时先让 AppKit 完成布局，再为 DLNA 重新计算标题位置和宽度，避免左侧附件位置变化导致文字覆盖红绿灯。全屏中交给 AppKit 管理。
- `flutter test --no-pub test/receiver_titlebar_settings_test.dart` 验证偏好恢复及原生调用。`python3 test/native/run_airplay_video_smoke.py` 使用 ffmpeg 生成本地样片，覆盖模拟焦点切换、标题布局和双协议 AVPlayer。实际手机投放、libmpv 播放与全屏切换仍需在重新构建的 AnyDeck 中目视验收。

## 虎牙直播等 libmpv 子窗口启动恢复

- 收到 `Play` 后若日志出现 `DLNA fallback window did not start`，说明旧版在 `isFlutterReady` 握手阶段超时，尚未下发 `dlnaOpen`。单凭此错误无法判断 CDN、鉴权或解码是否异常。
- `DlnaFallbackPlayer.open` 创建隐藏窗口后复用 `DebugMirrorWindowStartup.watch`。仅 macOS Debug 启动暂停模式下读取本机 VM Service 状态，不主动恢复断点。实际超时是否由调试器引起仍需现场确认。
- `startDlnaWindow` 每个窗口最多等待握手 5 秒，单次探测最多 500 毫秒。首次超时尝试隐藏和关闭旧窗口，重建一次。创建与清理耗时另计。停止或切源使旧启动请求失效。迟到的窗口若进入 Dart 并初始化后 15 秒未收到媒体，会自行关闭。已进入播放阶段的错误不会触发重建。
- 回归命令为 `script/flutter.sh test --no-pub test/core/dlna test/app/window/mirror/debug_mirror_window_startup_test.dart`。实机需连续用虎牙投放、停止、换房，核对首帧与旧窗口清理。
