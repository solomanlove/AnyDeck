import AppKit
import FlutterMacOS
import IOBluetooth

/// 系统蓝牙文件交换入口。地址来自用户在页面点选的已配对 OPP 设备，不与 LAN 名称拼接。
enum BluetoothFileExchangeBridge {
  private static let application = URL(fileURLWithPath: "/System/Applications/Utilities/Bluetooth File Exchange.app")
  private static let objectPush = IOBluetoothSDPUUID(uuid16: 0x1105)!

  static func register(on messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "any_deck/bluetooth_file_exchange", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "devices":
        result(devices().map { ["id": $0.key, "name": $0.value] }.sorted { $0["id"]! < $1["id"]! })
      case "send":
        guard let args = call.arguments as? [String: String], let id = args["id"],
              devices()[id] == args["name"], args["name"] != nil,
              let path = args["path"], path.hasPrefix("/"),
              (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        else { result(FlutterError(code: "device_or_file_unavailable", message: nil, details: nil)); return }
        handOff(path: path, result: result)
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  /// 系统可能返回重复的配对记录。同名、不同地址的设备仍可分别选择。
  private static func devices() -> [String: String] {
    var found = [String: String]()
    for device in IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? [] {
      guard device.isPaired(), let address = device.addressString, let name = device.name,
            !name.isEmpty, device.getServiceRecord(for: objectPush) != nil else { continue }
      found[address] = name
    }
    return found
  }

  /// 使用公开的文档打开接口，macOS 蓝牙文件交换会让用户选择最终收件设备。
  /// 打开文件成功只表示系统接管了传输，实际接收结果由手机和系统应用报告。
  private static func handOff(path: String, result: @escaping FlutterResult) {
    let config = NSWorkspace.OpenConfiguration()
    NSWorkspace.shared.open([URL(fileURLWithPath: path)], withApplicationAt: application, configuration: config) { _, error in
      DispatchQueue.main.async {
        if error == nil { result(nil) }
        else { result(FlutterError(code: "bluetooth_handoff_failed", message: nil, details: nil)) }
      }
    }
  }
}
