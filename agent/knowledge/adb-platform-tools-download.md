# AnyDeck 的 ADB 自动选源与安装

## 入口与状态

[环境服务](../../lib/core/adb/adb_environment_service.dart) 在启动时仅检查本机 ADB。用户点击安装或重新下载后，现有 `adbEnvironmentProvider` 管理本轮任务，忙碌时阻止重复安装和复查覆盖进度。没有新增依赖、持久化配置或窗口消息。

[安装弹窗](../../lib/features/devices/widgets/adb_environment_dialog.dart)、[多端引导](../../lib/features/devices/widgets/platform_environment_guide_dialog.dart) 与 [快速上手](../../lib/features/devices/widgets/quick_start_guide.dart) 共用 [进度展示](../../lib/features/devices/widgets/adb_download_progress.dart) 和 [中英文文案](../../lib/app/l10n/tables/app_l10n_device_connections.dart)。测速时没有传输快照，下载时显示来源、百分比与速度，收齐字节后显示 SHA-256 校验，校验通过才解压。

## 下载与安装

1. [下载器](../../lib/core/adb/platform_tools_download.dart) 复用更新模块的代理解析，向 Google 中国、腾讯云镜像和 Google 全球并行请求 `Range: bytes=0-65535`。探测限时 3 秒，核对 ZIP 头和部分响应区间，兼容忽略 Range 的整包响应。首个有效样本完成即启动下载，其他有效源按到达顺序备用，未通过探测的源排在最后。采样速度不保证全程最快。
2. 同时只下载一个整包。连接超时 5 秒，响应和数据空闲超时 10 秒。按单调时钟和实际落盘增量每 250 毫秒更新速度。连续 5 秒低于 100 KiB/s 且有测速更快的备用源时中断切换。每源只尝试一次整包，切换时丢弃残包并重置进度，禁止跨源拼接。
3. 不跟随重定向。严格限制包大小，在后台 Isolate 计算完整文件 SHA-256。网络或完整性错误触发切换，磁盘错误直接报告。所有源失败后允许手动重试。
4. 在应用工具目录下独立暂存。Windows 优先 tar，备用 PowerShell Expand-Archive。macOS 和 Linux 优先 unzip，备用 tar，随后 chmod。每条命令限时 15 秒。新工具通过 `adb --version` 后再替换应用目录、注册路径并刷新设备。切换目录失败时还原备份，若还原也失败，保留暂存目录中的 previous。

## 稳定版维护

[版本与摘要](../../lib/core/adb/platform_tools_package.dart) 固定为 37.0.3。升级时在 [Google SDK 清单](https://dl.google.com/android/repository/repository2-3.xml) 核对 platform-tools 的 channel-0，避免选到预览版。按 darwin、win、linux 分别从 Google 全球源获取固定版本 ZIP，核对字节数和清单校验值，计算官方原包的 SHA-256，逐一比对另外两源。同步更新数据与测试。不要在运行时从待验证镜像获取可信摘要。

## 验证与回归

```bash
script/flutter.sh test --no-pub test/platform_tools_download_test.dart test/adb_download_progress_test.dart test/device_quick_start_test.dart test/service_diagnostics_startup_test.dart test/harmony_environment_guide_test.dart test/ios_environment_guide_test.dart
```

- [本机 HTTP 用例](../../test/platform_tools_download_test.dart) 覆盖并发、错误响应、拒绝 Range、超时、低速、截断、同长度篡改和全部失败清理。
- [界面用例](../../test/adb_download_progress_test.dart) 覆盖中英文、明暗主题、窄窗、重复操作和切源后速度重置。
- 发布前在各系统的隔离用户目录中检查首次安装与覆盖安装，验证旧版占用时的失败提示、可执行权限及实际 USB 设备刷新。不要清理用户已有 ADB 或设备记录。
