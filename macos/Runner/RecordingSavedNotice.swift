import Cocoa
import FlutterMacOS

/// 原生录屏在 Dart 停止请求之外完成时，向所属窗口或仍在运行的主窗口投递路径。
enum RecordingSavedNotice {
  static func publish(_ path: String?, from origin: FlutterPluginRegistrar?) {
    guard let path, !path.isEmpty else { return }
    let mainWindow = (NSApp.delegate as? FlutterAppDelegate)?.mainFlutterWindow
    let main = mainWindow?.contentViewController as? FlutterViewController
    let messenger = origin?.view?.window != nil ? origin?.messenger : main?.engine.binaryMessenger
    guard let messenger else { return }
    FlutterMethodChannel(name: "anydeck/recording_saved", binaryMessenger: messenger)
      .invokeMethod("saved", arguments: path)
  }
}
