# GitHub macOS ad-hoc 自动发布

## 需求与范围

通过 GitHub Actions 构建当前 AnyDeck，使用免费 ad-hoc 签名，发布可下载的 DMG、ZIP、SHA-256 与安装说明。v1.0.0 首发为 arm64；v1.0.1 起采用 arm64/x86_64 独立原生构建，详见 `adb-macos-dual-architecture.md`。官网截图替换已按用户要求暂停，等待设备上线后另行通知。

## 发布入口

- Workflow：`.github/workflows/release-macos.yml`。新流程同时调用 [Linux x64 构建与验证](adb-linux-package.md)，正式发布和补发均从同一次成功运行合并 macOS 与 Linux 制品及 SHA256SUMS。
- Flutter 版本从 `.fvmrc` 读取；macOS 15 arm64 与 Intel Runner 分别安装本机 OpenSSL、libplist、pkg-config 及对应 Rust target。
- v1.0.4 起，Intel Runner 复用镜像自带的 Ruby 3，避免 Homebrew 从源码构建 Ruby、LLVM 和 Rust。两个架构都按 `Gemfile.lock` 安装 Bundler 和 CocoaPods，使用 `brew bundle --no-upgrade` 补齐缺失依赖。Intel 构建超时上限为 120 分钟。
- Intel 先串行运行真实 ADB 传输和通知转发，再并行运行其余所有 Flutter 测试。两次执行均须成功。260 MiB 测试放宽整包传输的等待上限，传输中并发查询的 5 秒限制、字节数和 SHA-256 校验保持不变。
- 测试前先执行 `flutter build macos --release --config-only --no-pub` 生成干净 Runner 必需的 Flutter/Xcode 配置。
- `script/build_macos.sh` 复用 Xcode 原生构建阶段及现有 ad-hoc 签名策略。
- `script/package_macos_release.sh` 调用验证器后生成 DMG、保留权限与符号链接的 ZIP、`SHA256SUMS` 与 `INSTALL-macOS.md`。
- 安装说明源文件：`agent/distribution/INSTALL-macOS.md`。

手动运行 Actions 的 `AnyDeck Desktop Release` 只构建与上传 Artifact；推送与 App 版本相同的 Tag 自动创建公开 Release：

```bash
git tag v1.0.0
git push origin v1.0.0
```

版本读取构建后 Info.plist，Tag 必须等于 `v<CFBundleShortVersionString>`。先更新 `pubspec.yaml` 再发布新版本。已有 Release 不自动覆盖，避免相同版本下悄悄替换安装包。

从 v1.0.5（构建号 6）起，发布工作流同时调用 [Windows x64 打包和安装验证](adb-windows-package.md)。两个 macOS 架构与 Windows 验证均通过后，正式发布和补发共用 `script/publish_desktop.py`。脚本核对 Tag、版本与各平台文件摘要，保留 macOS 自动更新 ZIP 的文件名，将 Windows 内部带版本号的文件改为固定名称，并生成覆盖六个安装包和两份安装说明的 `SHA256SUMS`。补发须使用包含三种平台制品的成功工作流。

v1.0.4 使用 `pubspec.yaml` 中的 `1.0.4+5`，构建号为 `5`。版本变更见 [Changelog](../../CHANGELOG.md#104)。本次 Share Core 锁定到 `e5b26e9553321a571ad5584f7b81d869b529a465`。发布前使用 `fetch_archive` 分别从私有远端读取 arm64 和 x86_64 制品，并与锁文件中的 SHA-256 核对。

## 一次性私有组件配置

默认 `GITHUB_TOKEN` 不能读取另一私有仓库。需要在 `AnyDeck-Share-Core` 配置专用 **只读 Deploy key**，将其私钥作为主仓库的 Actions Secret `SHARE_CORE_DEPLOY_KEY` 保存。不要使用个人主 SSH 私钥，也不要打开 Deploy key 的写权限。

1. 生成仅用于此 CI 的 Ed25519 key。
2. `AnyDeck-Share-Core → Settings → Deploy keys` 添加公钥，保持只读。
3. `AnyDeck → Settings → Secrets and variables → Actions` 添加 `SHARE_CORE_DEPLOY_KEY`，内容为该私钥。
4. 手动运行 Workflow，构建通过后再推送版本 Tag。

Workflow 在临时 SSH agent 中加载 key，通过 GitHub HTTPS metadata 取得 SSH host keys；结束获取步骤即销毁 agent。只提取锁文件指定 commit 下的制品，校验 SHA-256 后存入构建缓存。后续编译阶段不持有私有仓库凭据。缺少 Secret 时会在下载 SDK 和编译之前明确失败。

锁定的 commit 必须已推送到私有远端，不能仅存在于本地或相邻仓库缓存。首发所需的 `d33712f817d55ebfc21b9fd56bbc38c61930221d` 已通过独立分支 `codex/ci-artifact-0.3.10` 提供；保留该远端引用，确保干净 CI 能读取固定制品，无需改动私有仓库默认分支。

## 发布后同步官网

每次发布新的稳定版，包括通过恢复流程补发，都要完成以下步骤。草稿、预发布版和仅生成 Artifact 的构建不切换官网。

1. 确认目标 Tag 是 GitHub 最新正式版，公开下载并校验 Apple Silicon 和 Intel 的 DMG、ZIP，Windows x64 的 EXE、ZIP，以及 `SHA256SUMS`。附件不全或校验失败时保留原链接。
2. 在相邻的 `../AnyDeckWeb` 仓库同步 `download.html` 和 `en/download.html` 的版本文案、两个 DMG 按钮、两个 macOS ZIP 链接、Windows 安装版与便携版、校验清单与 Release 页面。链接固定到同一 Tag，更新下载页测试和知识库。
3. 在官网仓库运行 `npm test` 和 `npm run build`，检查差异，仅提交并推送本次官网改动，等待对应提交的 GitHub Pages 部署成功。
4. 回读线上[中文下载页](https://solomanlove.github.io/AnyDeckWeb/download.html)和[英文下载页](https://solomanlove.github.io/AnyDeckWeb/en/download.html)，逐项比对版本号、架构与公开附件地址。交付时附官网和 Release 链接。若同步失败，明确说明官网尚未更新，修复后重新核对。

## 验证门禁

```bash
python3 -m unittest discover -s test/script -v
./script/build_macos.sh
./script/package_macos_release.sh Products/AnyDeck.app build/release
```

- 检查 ad-hoc 签名与嵌套签名、arm64 架构、Rust 动态库/APK helper/Share Core 完整性。
- 检查实际链接的动态库，禁止开发机绝对依赖，要求 Frameworks 和 helper 相对依赖随包提供。Flutter 引擎未使用的默认 RPATH 不等于实际依赖，不单独拒绝。
- 真实最小 Mach-O fixture 覆盖版本不匹配、缺组件、签名篡改、Homebrew 绝对依赖和 ZIP/DMG 校验；归档解压后再次校验签名、执行权限与符号链接。
- 构建 job 只有主仓库只读权限，独立发布 job 才持有 `contents: write`，且不加载私有组件 key。

## 本地验证记录（2026-11-09）

- 37 项脚本回归通过；随后针对 fixture 与 CI Tag 隔离的修正，6 项发布回归再次通过。
- 完整 macOS Release 构建通过，35 个 Mach-O 文件通过签名、架构及实际依赖检查。
- 已生成约 55 MB DMG 与 50 MB ZIP，SHA-256 清单校验通过，DMG 镜像校验通过。
- Workflow 通过 actionlint（含 ShellCheck）验证。

## 云端首发记录（2026-11-09）

- 已推送 `v1.0.0`，指向主仓库 `cb40d0c3cb837644dcfa3cbea6ba496113b9e911`。
- [Actions 任务](https://github.com/solomanlove/AnyDeck/actions/runs/42562842273) 第一次执行因私有锁定 commit 未推送失败；补推上述独立制品分支后，重试同一任务成功。
- 干净 macOS Runner 的 37 项脚本测试、完整 Release 构建、35 个 Mach-O 文件验证、安装包生成和独立 publish job 均通过。
- [公开 Release](https://github.com/solomanlove/AnyDeck/releases/tag/v1.0.0) 已包含 DMG、ZIP、`SHA256SUMS` 和 `INSTALL-macOS.md`，不是 Draft 或 Prerelease。
- 已从公开附件地址重新下载并独立验证 GitHub digest 与 `SHA256SUMS`；DMG 镜像校验有效，ZIP 解压和 DMG 只读挂载后的 App 均通过 ad-hoc 签名、arm64 与 35 个 Mach-O 文件检查，DMG 的 Applications 链接正确。
- 下载验证产物保存在忽略目录 `build/release-verification/v1.0.0/`；未启动发布 App，其他 Mac 的首次打开与真机功能仍属于后续验收。
- 此次未修改 AnyDeckWeb，截图替换继续等待用户通知。

## 分发边界与回归

本通道没有 Developer ID、公证或摄像头扩展的正式 provisioning。用户首次启动可能需要在系统隐私与安全性中手动允许。虚拟摄像头不能按普通 ad-hoc 包激活；ADB/HDC/go-ios 等设备 CLI 仍按安装说明配置。

内嵌投屏从 `assets/scrcpy/scrcpy-server.jar` 提取设备端服务，并使用 Rust 引擎，无需安装外部 scrcpy。安装说明中的必装命令仅包含 `android-platform-tools`；已发布 v1.0.1 的“电脑本地录制”仍依赖外部 scrcpy；当前源码已改用内置 Rust H.264/AAC MP4 录制，后续重新构建的安装说明已移除此可选依赖。实现和未验收边界见 [Rust 电脑本地录制](adb-rust-host-recording.md)。

v1.0.0 首发二进制与原始校验记录保留；发布页同步更正说明，并补充 `INSTALL-macOS-corrected.md` 与 `SHA256SUMS-corrected`。后续构建会从已修正的 `agent/distribution/INSTALL-macOS.md` 自动生成包内说明。

不修改 Dart UI、投屏链路、Isolate 通信、主题或国际化。脚本与包验证不证明其他 Mac 的真实启动、USB/无线设备连接和 Camera Extension 激活已验收。首发后应在另一台 Apple Silicon Mac 从浏览器下载安装，并验证主窗口、APK 分析、设备连接和投屏。

回退 workflow 可 revert 对应 commit；回退公开版本应发布新版本或在 GitHub Releases 撤回问题版本，不覆盖既有二进制附件。
