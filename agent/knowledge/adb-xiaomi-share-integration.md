# 小米文件互传

AnyDeck 的“文件互传”可通过私有 Share Core 对接小米手机的系统分享面板。设备连接同一 LAN，手机开启小米互传并允许附近发现。电脑以普通附近设备名称出现，电脑端无需登录小米账号，手机无需安装伴侣 App。

## 入口与确认

- 开启接收后，App 按 IPC 3 的 `hello.experimental.xiaomi` 判断本轮 Core 的双向能力。只有显式布尔值 `true` 才展示小米设备和使用指引。旧 Core 缺少字段时继续提供原有功能。
- 小米设备使用 Core 报告的端口和协议，附近头像使用现有小米 Logo。点击头像或拖入文件后走现有批次选择、确认、队列与取消流程。
- 手机来件进入现有通知和确认弹窗。App 向本次接收进程写入一次 `accept` 或 `reject`，沿用 30 秒确认期限、既有接收目录、进度与整批完成校验。
- SQLite 沿用现有 `protocol` 列记录 `xiaomi`，历史重试按协议和地址寻找设备。旧记录继续按 Huawei 读取。

## Core 接口

发现、接收和小米发送命令可携带 `local_instance_id`。主窗口在一次运行中生成并复用 8 位大写十六进制随机 ID，供连续监听窗口和发送进程使用。会话密钥归私有 Core 管理。

双向能力随锁定的 Core 制品提供。Flutter 回归覆盖三协议同 IP、旧制品能力门控、实例 ID、重复决策、批次历史与 Logo。独立 PoC 的 Xiaomi 17 手机→电脑验收只覆盖该方向，正常 App 的双向结果需以使用对应 Core 的真机记录为准。

```sh
script/flutter.sh test --no-pub test/core/nearby_share test/features/harmony_share_protocol_test.dart test/features/harmony_share_offer_presenter_test.dart test/features/harmony_share_error_test.dart
```
