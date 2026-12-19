# macOS arm64 与 Intel 分架构发布

## 需求与交付

从 v1.0.1 起分别构建 Apple Silicon（arm64）与 Intel（x86_64）安装包，保持 ad-hoc 签名。两个架构全部验证成功才创建 Release，官网在 Release 确认可下载后更新对应入口；不替换截图。

## 构建链路

- Xcode 的三个项目配置通过共用 `Architecture.xcconfig` 将 `NATIVE_ARCH_64_BIT` 的 arm64e/arm64 映射为 arm64、x86_64 保持 x86_64，显式 `ARCHS` 仍可覆盖。CocoaPods 默认跟随宿主，也接受 `ANYDECK_TARGET_ARCH`。本地打包脚本同步设置 `ANYDECK_TARGET_ARCH` 与 `FLUTTER_XCODE_ARCHS`，避免三条构建链路架构不一致。Debug 的 SDK destination 兼容及 Release 修复见 [macOS Debug 目标兼容](adb-macos-debug-destination.md)。
- Actions matrix 在 `macos-15` 和 `macos-15-intel` 分别构建。设置 `FLUTTER_XCODE_ARCHS` 显式传递单一架构，关闭 SDK 的 arm64-only feature flag，避免 Intel Release 被覆盖成 arm64。
- 工具链版本由 `.fvmrc`、`rust-toolchain.toml`、`Gemfile.lock` 统一提供，先执行环境检查；初始化与 CLI/IDE 共用入口见 [多机开发工具链](adb-development-toolchain.md)。
- Rust bridge 与 APK helper 使用既有 aarch64/x86_64 target 路由；每个 Runner 使用本架构的 OpenSSL/libplist。
- Share Core 私有仓库构建 Intel 制品，检查所有 helper 和 OpenSSL 的 x86_64 slice、签名，执行 IPC hello 与真实双向 loopback 互传。主仓库只读取固定 commit 下的两个 ZIP，分别校验 SHA-256。
- `script/package_macos_release.sh <App> <output> [arm64|x86_64]` 默认采用宿主架构，生成对应名称的 DMG、ZIP、通用安装说明与校验清单。
- 发布 job 分别下载两个 Artifact，先检查安装说明一致，再合并校验清单并验证四个安装包。使用新 Tag 创建新 Release，不覆盖 v1.0.0。

## 验证与边界

`verify_macos_release.py --arch` 检查 Share Core manifest 架构、包内全部 Mach-O 的目标 slice、ad-hoc/嵌套签名与依赖完整性。`smoke_macos_release.py` 必须在匹配的原生宿主上执行，真实启动随包 Core IPC hello 与 APK helper 分析内置测试 APK；CI 的 `--launch-app` 额外验证 App 进程启动后存活 8 秒并回收进程，不访问手机。这是启动存活检查，不证明窗口视觉或设备功能已验收。

当前 40 项本地脚本回归通过，包含错误架构标记拦截、符号链接与执行权限保留、两个 Xcode target 的两种架构设置及签名权限隔离；新增 Intel manifest 安装回归也已通过。CI 对应架构将再次执行完整测试。

私有 Intel 制品锁定至 `0de9b2e71479b373d0eed96c0783dd089c8a8e15`；[原生 CI](https://github.com/solomanlove/AnyDeck-Share-Core/actions/runs/42629522946) 已通过 40 项 Swift、Rust 离线与 integration 回归及两份真实 Core 双向文件互传。arm64 ZIP 内容保持原锁定制品不变。

私有 Core 原有物理广播测试在 Hosted Runner 缺少 LAN 路由，出现 `HostUnreachable (65)`；Intel 制品流程显式过滤这一个环境用例，保留其余离线/loopback 回归。Intel 手机无线投屏、蓝牙、旧 macOS 版本及 Camera Extension 激活仍需真实设备验收，不能由编译和 helper 检查推导完成。

本次不改 Dart 业务、投屏协议、Isolate、主题或可见文案；原有摄像头正式签名与本地 ad-hoc 权限隔离继续有效。

## 维护

```bash
python3 -m unittest discover -s test/script -v
actionlint .github/workflows/release-macos.yml
git tag v1.0.1
git push origin v1.0.1
```

修复必须先通过手动 Workflow 验证，再创建新版本 Tag。两个架构任意一个失败时不会执行发布 job。

## 首轮双架构 CI 证据

[手动验证 42630601956](https://github.com/solomanlove/AnyDeck/actions/runs/42630601956) 的 arm64 与 x86_64 job 均成功，各执行 40 项打包回归。各自的 35 个 Mach-O 架构与 ad-hoc 签名检查、DMG/ZIP 校验、Core IPC、真实 APK 分析及 App 进程存活 8 秒全部通过。验证的 App commit 为 `af58879c2a0b19a938df5371f24ea5ee55cdfb6e`，对应 v1.0.1 Tag。

Tag 首轮 arm64 在获取 `api.github.com/meta` 时遇到 HTTP 403，尚未进入编译；Intel 未受影响。后续 workflow 改用该 job 的短期 `github.token` 获取公开主机公钥，避免匿名 API 配额耗尽；只读私有 Deploy key 的权限与使用方式不变，未放宽 SSH 主机身份检查。

## 已验证产物的发布恢复

`.github/workflows/publish-macos-verified.yml` 接受目标 Tag 与完整成功的来源 run ID。仅允许同仓库 macOS Release Workflow 的 push/workflow_dispatch 事件，且来源 commit 必须与 Tag 完全一致；失败、未完成、PR 或不同 commit 均拒绝。恢复流程重新下载两个 Artifact、验证 SHA-256、解压并校验所有 Mach-O/签名/依赖，额外执行 Intel helper 与启动检查，再合并四个包发布，仍不覆盖已有 Release。来源策略有正反向单元测试。

这是 Runner 排队或网络错误后的恢复入口，不改变 Tag 的代码或降低原生构建与 smoke 门禁。正常 Tag 自动发布流程保持原样。

## 正式交付记录（2026-11-09）

v1.0.1 已公开发布，含 arm64/x86_64 的 DMG 与 ZIP、共用安装说明及 SHA256SUMS。Tag 自动构建首轮遭遇匿名 API 403；Intel 正式构建验证成功后，arm64 重试长时间等待 Runner，因此取消该重复构建。最终通过[发布恢复 42639483206](https://github.com/solomanlove/AnyDeck/actions/runs/42639483206)复用完整成功的同 commit 双架构手动构建（42630601956），两架构均重新检查 35 个 Mach-O 的架构/签名/依赖及校验和，Intel 再次通过 helper 与启动检查。

[Release](https://github.com/solomanlove/AnyDeck/releases/tag/v1.0.1) 确认为非 Draft / Pre-release，共 6 项附件；公开 API digest 与实际下载的 SHA256SUMS 一致，四个包的公网 Range 下载均返回 HTTP 206。

[官网部署 42639812891](https://github.com/solomanlove/AnyDeckWeb/actions/runs/42639812891) 已成功，官网提供两个 CPU 的独立入口。官网发布仅包含下载页、测试与知识库，未改截图或 CSS；另一项局域网共享提交保留在本地，未混入本次上线。设备连接、Intel 蓝牙及旧 macOS 仍不属于此次 Hosted Runner 验收范围。

## 首页更新提醒与设置页重启安装

「关于 → 自动更新」默认开启。首次显示首页并读到已保存的开关后，共享 Controller 静默查询 Release 元数据。关闭开关会跳过启动检查和自动下载，手动检查仍可用。仅在首页可见、没有其他弹窗且发现更高版本时提示一次。首页显示 Release 的正文和当前、目标版本，符合条件的 ZIP 复用设置更新流程自动下载。稍后处理时，设置侧栏、关于分类（含窄屏菜单）和版本号行仍显示更新标记。手动检查与首页复用进行中的请求，同版本、领先版本和首次查询失败时均不弹窗。

- 「检查更新」按 `FLUTTER_BUILD_NAME` 和最新稳定 Release 的语义版本比较。仅发现更高版本、同架构 ZIP 且元数据包含长度和 SHA-256 时，主窗口共享任务才自动下载。再次打开弹窗会连接已有任务。最新版本仍提供手动 DMG 入口。
- ZIP 写入 Application Support 下的 `updates/`，按 Release 附件 URL、长度和 SHA-256 隔离。启用自动更新时首页会下载新附件或续传同一附件，安装仍需用户确认。下载中断后弹窗显示已落盘进度，可点击「继续下载」。
- 续传按半包的实际字节数发送 HTTP Range。收到匹配的 206 后追加，服务器返回 200 时从头覆盖，416 或错误区间时重新请求整包。完整文件在后台 Isolate 校验官方 Release 的 SHA-256 后才进入待重启状态，跨启动复用完整包也会重新校验。
- 用户点击「重启并更新」后，当前 App 内签名的 `Contents/Helpers/anydeck-updater` 在安装目录旁建立同卷私有目录，复核摘要，解包并检查 Bundle ID、发布版本、Mach-O 架构和嵌套签名。无法写入安装目录或验证失败时，主进程继续运行。
- Helper 回报就绪后主窗口走正常退出流程。Helper 确认父进程退出，再用 `renamex_np(RENAME_SWAP)` 原子替换并按原路径启动。Launch Services 拒绝启动时交换回旧包并重新打开。此回滚覆盖启动请求失败，应用启动后的业务崩溃由崩溃诊断处理。
- 原生安装流程使用 `python3 -m unittest discover -s test/script -p test_macos_updater.py` 在独立临时目录打包、签名并启动测试 App，验证真实替换和失败恢复。

### 更新代理与连接超时

浏览器手动下载 DMG，应用内通过 GitHub API 查询版本，再从 GitHub 及重定向域名下载 ZIP。API 查询成功不能证明附件域名可达。旧版 Dart 客户端只读取进程代理环境变量，从访达启动时可能直连超时，导致 `update.part` 一直为空。

- [更新网络配置](../../lib/core/update/update_http_client.dart)仅用于版本检查和 ZIP。优先保留 `https_proxy`、`HTTPS_PROXY` 及 `no_proxy`、`NO_PROXY` 规则。未指定 HTTPS 代理时，macOS 通过 `runBoundedProcess` 异步执行 `/usr/sbin/scutil --proxy`，探测超时设置为 2 秒。读取顶层启用的 HTTPS 代理，按每次请求的实际主机名判断域名例外和简单主机名。未启用、配置无效或探测失败时沿用 Dart 默认路径。未解析 PAC、SOCKS 和网卡专属代理。
- [下载存储](../../lib/core/update/update_download_store.dart)在同一轮 Range 请求中复用代理设置，重试时重新读取。连接超时 15 秒，等待响应头上限 30 秒，传输中连续 45 秒没有数据会中断。继续下载时使用实际文件长度，仍须通过 SHA-256 校验。
- [共享更新弹窗](../../lib/features/widgets/dashboard_update_dialog.dart)首次下载先显示「正在连接更新服务器」，首批字节写入后显示进度，不足 1% 显示「<1%」。已有半包时直接恢复已保存进度。检查超时可重试或打开发布页，下载超时可继续下载或在浏览器获取同架构 DMG。首页与设置页共用任务，连接中再次检查不会发起第二次下载。

### 更新弹窗布局与发布说明

- 首页与设置页共用 `DashboardUpdateDialog`。顶部固定新版标题与当前版本，底部固定下载进度、实际校验结果和操作按钮。只有中间的 `UpdateReleaseNotes` 滚动，进度刷新时复用正文，保留阅读位置。
- `script/publish_desktop.py` 将 Windows 和 macOS 安装文档合并为 Release 正文。`UpdateNoteBlock.parse` 根据目标版本匹配其中的 `## vX.Y.Z 更新内容`，只展示本次变更，跳过旧版升级引导、平台安装说明、设备工具、功能边界、手动校验和反馈链接。GitHub Release 原文与应用内 SHA-256 校验保持不变。
- 没有版本化更新标题时，兼容通用更新标题和无标题的简短纯文本。若只有其他版本的更新或安装章节，隐藏正文，避免误展示旧版说明。
- `test/dashboard_update_dialog_test.dart` 验证多版本匹配、双平台说明过滤、纯文本兼容、中英文、明暗主题、700 × 400 最小窗口下的固定区域和进度更新。

```bash
script/flutter.sh test --no-pub test/anydeck_update_proxy_test.dart test/anydeck_update_download_test.dart test/anydeck_update_test.dart test/dashboard_update_dialog_test.dart test/home_update_prompt_test.dart test/automatic_update_settings_test.dart
```

2026-12-14 在 Apple Silicon Mac 上使用独立临时目录，清除验证进程的代理环境变量，调用更新模块查询公开 Release、完整下载 v1.0.4 arm64 ZIP，再用真实前 2 MiB 作为续传检查点单独验证。两次均得到 55,009,384 字节并通过 SHA-256。测试未覆盖已安装 App 的窗口操作、覆盖安装与重启。
