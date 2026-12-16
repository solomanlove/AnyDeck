import AVFoundation
import Cocoa
import FlutterMacOS

/// 使用真实 AVPlayer/NSWindow，仅模拟 Flutter 消息传输；不启动 AnyDeck 主程序。
final class PlayerTestMessenger: NSObject, FlutterBinaryMessenger {
  private var handlers: [String: FlutterBinaryMessageHandler] = [:]
  private let codec = FlutterStandardMethodCodec.sharedInstance()
  var failures: [String] = []
  var playbackActions: [[String: Any]] = []

  func send(onChannel channel: String, message: Data?) {
    if let message = message {
      let call = codec.decodeMethodCall(message)
      if call.method == "playbackAction" {
        precondition(channel == "any_deck/dlna_player")
        playbackActions.append(call.arguments as! [String: Any])
      }
      if call.method == "playerFailed" { failures.append(channel); FileHandle.standardError.write(Data("failure=\(String(describing: call.arguments))\n".utf8)) }
    }
  }
  func send(onChannel channel: String, message: Data?, binaryReply: FlutterBinaryReply?) {
    send(onChannel: channel, message: message)
    binaryReply?(codec.encodeSuccessEnvelope(nil))
  }
  func setMessageHandlerOnChannel(_ channel: String, binaryMessageHandler handler: FlutterBinaryMessageHandler?) -> FlutterBinaryMessengerConnection {
    handlers[channel] = handler
    return 1
  }
  func cleanUpConnection(_ connection: FlutterBinaryMessengerConnection) {}

  @discardableResult
  func call(_ channel: String, _ method: String, _ arguments: Any? = nil) -> Any? {
    var reply: Any?
    guard let handler = handlers[channel] else { fatalError("Missing handler: \(channel)") }
    handler(codec.encode(FlutterMethodCall(methodName: method, arguments: arguments))) { data in
      if let data = data { reply = self.codec.decodeEnvelope(data) }
    }
    precondition(!(reply is FlutterError), "Method failed: \(method)")
    return reply
  }
}

@main
struct AirPlayVideoPlayerSmoke {
  static func wait(_ condition: () -> Bool, seconds: Double = 10) {
    let deadline = Date().addingTimeInterval(seconds)
    while !condition() && Date() < deadline {
      RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    }
    precondition(condition(), "Timed out waiting for native player")
  }

  static func videoReady(_ title: String) -> Bool {
    NSApp.windows.contains { window in
      window.title == title && window.isVisible &&
        ((window.contentView?.layer as? AVPlayerLayer)?.isReadyForDisplay ?? false)
    }
  }

  /// 验证真实播放器按钮发出的动作、状态回显与 AirPlay 窗口隔离。
  static func checkControls(_ messenger: PlayerTestMessenger, _ channel: String) {
    let window = NSApp.windows.first { $0.title == "DLNA isolation regression" }!
    let other = NSApp.windows.first { $0.title == "AirPlay native regression" }!
    // AppKit 可额外插入系统标题栏控件，按按钮的目标对象查找业务控件。
    func playbackButtons(_ target: NSWindow) -> [NSButton] {
      for accessory in target.titlebarAccessoryViewControllers {
        let items = accessory.view.subviews.compactMap { $0 as? NSButton }
        if items.first?.target is DlnaPlaybackButtons { return items }
      }
      return []
    }
    precondition(playbackButtons(other).isEmpty)
    precondition(other.titleVisibility == .visible)
    precondition(other.titlebarAccessoryViewControllers.contains { ($0.view as? NSButton)?.target is DlnaTitlebarPinControl })
    let buttons = playbackButtons(window)
    precondition(buttons.count == 3)
    // 实际播放中缩窄窗口和更新名称，确保按钮始终保留点击空间，系统仍能读到完整名称。
    let originalTitle = window.title
    let originalSize = window.contentView!.frame.size
    let left = window.titlebarAccessoryViewControllers.first { $0.layoutAttribute == .left }!.view
    let title = left.subviews.compactMap { $0 as? NSTextField }.first!
    window.setContentSize(NSSize(width: 303, height: 180))
    messenger.call(channel, "setTitle", "AnyDeck-MacBook-DLNA")
    precondition(window.title == "AnyDeck-MacBook-DLNA" && title.stringValue == window.title)
    precondition(title.frame.width < title.cell!.cellSize.width && !title.isHidden)
    precondition(title.convert(title.bounds, to: nil).maxX + 6 <= buttons[0].convert(buttons[0].bounds, to: nil).minX)
    // 在实际 AVPlayerLayer 上方检查悬停提示，图标点击后直接更新操作文案。
    func hover(_ index: Int, _ inside: Bool) {
      let event = NSEvent.enterExitEvent(
        with: inside ? .mouseEntered : .mouseExited, location: .zero, modifierFlags: [],
        timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
        trackingNumber: 0, userData: nil)!
      if inside { buttons[index].mouseEntered(with: event) } else { buttons[index].mouseExited(with: event) }
    }
    func hintText() -> String? {
      let content = window.contentView!
      content.layoutSubtreeIfNeeded()
      guard let hint = content.subviews.last as? NSVisualEffectView, hint.material == .toolTip else { return nil }
      let label = hint.subviews.compactMap { $0 as? NSTextField }.first!
      precondition(!hint.isHidden && !hint.visibleRect.isEmpty && label.frame.width >= label.intrinsicContentSize.width)
      return label.stringValue
    }
    func update(_ paused: Bool, _ muted: Bool, fallback: Bool = false) {
      messenger.call(channel, "setPlaybackControls", [
        "generation": 1, "fallback": fallback, "enabled": true, "paused": paused, "muted": muted,
      ] as [String: Any])
    }
    messenger.call(channel, "setPinLabels", [
      "pin": "Pin", "unpin": "Unpin", "play": "Resume (Space)", "pause": "Pause (Space)",
      "mute": "Mute (M)", "unmute": "Unmute (M)",
    ])
    update(false, true)
    precondition(buttons[0].isEnabled && buttons[1].isEnabled)
    hover(0, true)
    precondition(hintText() == "Pause (Space)")
    buttons[0].performClick(nil)
    messenger.call(channel, "pause")
    update(true, true)
    let player = (window.contentView?.layer as! AVPlayerLayer).player!
    precondition(player.rate == 0 && hintText() == "Resume (Space)")
    hover(0, false)
    hover(1, true)
    precondition(hintText() == "Unmute (M)")
    buttons[1].performClick(nil)
    messenger.call(channel, "setVolume", 0.35)
    messenger.call(channel, "setMute", false)
    update(true, false)
    precondition(!player.isMuted && hintText() == "Mute (M)")
    hover(1, false)
    precondition(hintText() == nil)
    buttons[1].performClick(nil)
    messenger.call(channel, "setMute", true)
    update(true, true)
    precondition(player.isMuted && abs(player.volume - 0.35) < 0.001)
    buttons[0].performClick(nil)
    messenger.call(channel, "play")
    update(false, true)
    wait { player.rate > 0 }
    precondition(messenger.playbackActions.map { $0["action"] as! String } == ["pause", "unmute", "mute", "play"])
    precondition(messenger.playbackActions.allSatisfy {
      $0["generation"] as? Int == 1 && $0["fallback"] as? Bool == false
    })
    window.setContentSize(originalSize)
    precondition(title.frame.width >= title.cell!.cellSize.width)
    messenger.call(channel, "setTitle", originalTitle)
    precondition(title.stringValue == originalTitle)

    // 复用子窗口的图钉安装入口，切至 libmpv 后旧窗口不能继续控制新播放器。
    let fallback = NSWindow(contentRect: window.frame, styleMask: [.titled], backing: .buffered, defer: false)
    fallback.isReleasedWhenClosed = false
    defer { fallback.close() }
    _ = DlnaTitlebarPinControl.install(on: fallback) {}
    update(false, true, fallback: true)
    precondition(!buttons[0].isEnabled && !buttons[1].isEnabled)
    let child = playbackButtons(fallback)
    child[0].performClick(nil)
    precondition(messenger.playbackActions.last?["fallback"] as? Bool == true)
    print("PASS: DLNA controls, mute volume, fallback routing and AirPlay isolation")
  }

  static func main() {
    precondition(CommandLine.arguments.count == 3, "Pass local HTTP MP4 and HLS URLs")
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.accessory)
    NSApp.finishLaunching()
    let messenger = PlayerTestMessenger()
    let airplay = "any_deck/airplay_player"
    let dlna = "any_deck/dlna_player"
    DlnaPlayerBridgeService.airplay.setup(messenger: messenger)
    DlnaPlayerBridgeService.shared.setup(messenger: messenger)
    defer {
      messenger.call(airplay, "close")
      messenger.call(dlna, "close")
    }
    messenger.call(airplay, "setMute", true)
    messenger.call(dlna, "setMute", true)
    messenger.call(airplay, "setTitle", "AirPlay native regression")
    messenger.call(dlna, "setTitle", "DLNA isolation regression")
    messenger.call(airplay, "setAppearance", "light")
    messenger.call(dlna, "setAppearance", "light")
    func state() -> [String: Any] {
      messenger.call(airplay, "playbackState") as! [String: Any]
    }
    for (index, url) in CommandLine.arguments.dropFirst().enumerated() {
      messenger.call(airplay, "playUrl", ["url": url, "generation": index + 1,
        "position": 1.0, "rate": 1.0, "loadingText": "Loading"])
      FileHandle.standardError.write(Data("sample \(index): waiting for first frame\n".utf8))
      wait { videoReady("AirPlay native regression") && (state()["position"] as! Double) > 1.2 }
      messenger.call(airplay, "setRate", 0.0)
      wait { (state()["rate"] as! Double) == 0 }
      FileHandle.standardError.write(Data("seeking sample \(index)\n".utf8))
      messenger.call(airplay, "seek", 4.0)
      wait { abs((state()["position"] as! Double) - 4) < 0.3 }
      messenger.call(airplay, "setRate", 1.0)
      wait { (state()["position"] as! Double) > 4.3 }
    }
    messenger.call(dlna, "playUrl", ["url": CommandLine.arguments[1], "generation": 1])
    wait { videoReady("DLNA isolation regression") }
    checkControls(messenger, dlna)
    // Flutter 只需向主通道发送一次设置，两个协议的窗口按各自焦点响应。
    for enabled in [false, true] {
      messenger.call(dlna, "setHideTitlebarOnBlur", enabled)
      for title in ["AirPlay native regression", "DLNA isolation regression"] {
        let window = NSApp.windows.first { $0.title == title }!
        let hidden = enabled && !window.isKeyWindow
        precondition(window.titlebarAppearsTransparent == hidden)
        precondition(window.titlebarAccessoryViewControllers.allSatisfy {
          $0.view.isHiddenOrHasHiddenAncestor == hidden
        })
      }
    }
    for title in ["AirPlay native regression", "DLNA isolation regression"] {
      let window = NSApp.windows.first { $0.title == title }!
      precondition(window.appearance?.name == .aqua, "Light theme was not applied to \(title)")
    }
    messenger.call(airplay, "setAppearance", "dark")
    messenger.call(dlna, "setAppearance", "dark")
    for title in ["AirPlay native regression", "DLNA isolation regression"] {
      let window = NSApp.windows.first { $0.title == title }!
      precondition(window.appearance?.name == .darkAqua, "Dark theme was not applied to \(title)")
    }
    messenger.call(airplay, "setAppearance", "system")
    messenger.call(dlna, "setAppearance", "system")
    for title in ["AirPlay native regression", "DLNA isolation regression"] {
      let window = NSApp.windows.first { $0.title == title }!
      precondition(window.appearance == nil, "System theme was not restored for \(title)")
    }
    precondition(messenger.failures.isEmpty, "Native player reported a failure")
    let missing = URL(string: CommandLine.arguments[1])!.deletingLastPathComponent().appendingPathComponent("missing.mp4")
    messenger.call(airplay, "playUrl", ["url": missing.absoluteString, "generation": 3,
      "failureText": "Expected failure"])
    wait { (state()["state"] as! Int) == 2 }
    precondition((state()["rate"] as! Double) == 0, "Failed video kept playing audio")
    messenger.call(airplay, "close")
    precondition(videoReady("DLNA isolation regression"), "AirPlay close stopped DLNA")
    print("PASS: MP4/HLS first frame, progress, initial position, pause/seek/resume, independent DLNA window, failure pauses playback")
  }
}
