# 小米文件互传

AnyDeck 的“文件互传”可通过私有 Share Core 对接小米手机的系统分享面板。设备连接同一 LAN，手机开启小米互传并允许附近发现。电脑以普通附近设备名称出现，电脑端无需登录小米账号，手机无需安装伴侣 App。

## 使用收件版

1. 退出已运行的另一份 AnyDeck，打开本地收件版。在“文件互传”中开启接收。
2. 让电脑与手机接入同一 Wi-Fi。在 Xiaomi 17 的系统分享面板选择电脑的显示名称。
3. 在 AnyDeck 确认接收。完成后可以从传输历史打开文件或所在目录。

## 入口与确认

- 收件版通过 IPC 3 的 `hello.experimental.xiaomi_receive` 声明小米收件能力。手机在原生分享面板选择电脑后，AnyDeck 使用已有确认和保存流程。收件版在「附近」显示当前监听发现的小米设备，标注「仅支持手机发到电脑」。该头像禁用点选和拖放，历史发送重试仍按双向能力判断。
- 开发构建可用 `hello.experimental.xiaomi` 同时声明两个方向。旧版双向候选继续兼容，旧版 Core 缺少两个能力字段时保持原有功能。
- 启用发送的开发构建使用 Core 报告的端口、协议和现有小米 Logo。点击头像或拖入文件走已有批次选择、发送队列与取消流程。
- 手机来件进入现有通知和确认弹窗。App 向本次接收进程写入一次 `accept` 或 `reject`，沿用 30 秒确认期限、既有接收目录、进度与整批完成校验。
- SQLite 沿用现有 `protocol` 列记录 `xiaomi`，历史重试按协议和地址寻找设备。旧记录继续按 Huawei 读取。

## Core 接口

发现、接收和小米发送命令可携带 `local_instance_id`。主窗口在一次运行中生成并复用 8 位大写十六进制随机 ID，供连续监听窗口和发送进程使用。会话密钥归私有 Core 管理。

2026-11-30 在 Xiaomi 17（MIShare 5.5）及候选 AnyDeck 上完成两次入站。手机从系统分享栏选择电脑，两份 38 B 收件的 SHA-256 与手机源文件一致，历史记录为 `xiaomi / receive / succeeded`。另一次请求在确认窗口超时，历史记录为 `timedOut`，接收字节数为零。手机沿用原账号，电脑使用匿名身份。

反向 Lyra 请求使用 AnyDeck 自有应用标识。手机在“所有人（10 分钟）”内完成密钥协商，随后在弹出原生文件确认之前拒绝建立业务通道。App 用 `peer_declined_service` 提示该情形；手机用户主动点拒绝时使用 `user_rejected`。主仓库构建锁定 Core 0.5.0 的双架构收件制品，电脑发往小米的入口保持关闭。互传联盟 BLE/LAN 发送在私有 Core 中保留作开发验证；本机 1 GiB 文件校验通过，2026-12-01 在 Xiaomi 17 上关闭「所有人」后，Mac 在 9 秒内未发现联盟广播；恢复后在 14 秒内重新发现，定向 GATT 读取返回 P2P、state=0、带公钥、wlan_capable=false。该次普通 BLE 收件进入 Wi-Fi Direct，当前开发路由需要对端支持同 LAN 协商。手机端原生确认与收件哈希仍待验证。Flutter 回归覆盖三协议同 IP、旧制品能力门控、实例 ID、重复决策、批次历史与 Logo。

```sh
script/flutter.sh test --no-pub test/core/nearby_share test/features/harmony_share_protocol_test.dart test/features/harmony_share_offer_presenter_test.dart test/features/harmony_share_error_test.dart
```

## Mac 用系统蓝牙向手机发送文件

在 macOS 蓝牙设置完成配对，打开 AnyDeck「文件互传 → 系统蓝牙发送」。该区列出系统已配对且已缓存 Object Push 服务的设备；配对后可手动刷新。同一地址的重复记录合并，同名不同地址分别展示。该入口可独立于局域网接收开关工作。手机无需安装应用，Mac 无需使用小米账号。

点选手机，选择一个文件并在 AnyDeck 确认。AnyDeck 调用 macOS 的标准打开文档接口，将文件交给「蓝牙文件交换」。在系统窗口再次核对收件设备，点「发送」，按手机提示操作。Apple 管理实际 Bluetooth Object Push 传输；AnyDeck 显示交付提示，系统窗口和手机提供传输结果。该入口不创建小米原生互传成功历史。

2026-12-01 从正常 Debug App 的该入口选择 Xiaomi 17，确认发送 101 字节的测试文件，并在 macOS 蓝牙窗口选择同一手机。手机文件保存在 `Download/`，系统为名称追加时间后缀。Mac 源文件和手机落盘文件的 SHA-256 均为 `1aec493044141c52ef9a581737aee9fd4f14b7709330a930078f8c2609a21376`。ADB 仅用于真机验证操作和文件校验。该结果验证系统蓝牙单文件发送；Lyra 和联盟 Wi-Fi Direct 的出站验收独立记录。

## 官方客户端访客发送对照

2026-12-01，在 Mac 的「小米互联服务」3.0.300 (285) 设置页退出小米账号后，从「小米互传 → 发文件 → 其他设备」选择 Xiaomi 17。手机使用内置 MIShare 5.5.0，开启「所有人（10分钟）」。首次确认后手机提示连接失败。在原发送窗口再次点选 Xiaomi 17，手机在系统通知栏显示 Mac 来源和「接收1个文件」。点「接收」后，62 字节文件写入 `Download/MiShare/`，与 Mac 源文件的 SHA-256 同为 `6f948878c07c9d974863a70aedad3371d5b0db2b3caf415cec1a907267dbdb1c`。

| 同一台手机上的观测点 | 官方客户端（已退出账号） | 私有 Core（自有标识 `com.github.anydeck`） |
| --- | --- | --- |
| 服务确认 | 手机在 `checkConfirmValid` 记录 `apple=true`，随后 `rejectCode=0` | 同日使用 Core 发现的文件服务端口发送，手机在同一处记录 `apple=false`，随后 `rejectCode=888` |
| 手机接收与完成 | Mac 记录 `WifiLan`、`kSendRequest`。手机确认后，Mac 发送文件并收到 `kSendFileCompleteResponse` | Core 返回 `peer_declined_service`，流程在文件请求和系统接收通知之前结束 |

这组实测表明，打开「所有人」后手机仍会校验发起方。日志给出了客户端分类和服务应答，判定依据是否涉及签名、授权或其他字段仍待证实。官方访客发送成功只验证了官方客户端，以 AnyDeck 自有标识发送时应继续按收件版能力展示。
