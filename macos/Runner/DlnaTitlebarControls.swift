import Cocoa

/// 主窗口确认的媒体代次、播放器类型及操作状态。
struct DlnaPlaybackState {
  let generation: Int
  let fallback: Bool
  let enabled: Bool
  let paused: Bool
  let muted: Bool

  init?(_ arguments: Any?) {
    guard let state = arguments as? [String: Any],
          let generation = state["generation"] as? Int,
          let fallback = state["fallback"] as? Bool,
          let enabled = state["enabled"] as? Bool,
          let paused = state["paused"] as? Bool,
          let muted = state["muted"] as? Bool else { return nil }
    self.generation = generation
    self.fallback = fallback
    self.enabled = enabled
    self.paused = paused
    self.muted = muted
  }
}

/// 两种 DLNA 播放窗口共用的标题栏图钉，窗口释放时一并回收。
final class DlnaTitlebarPinControl: NSObject {
  enum Player { case avPlayer, libmpv, airPlay }

  private static var associationKey: UInt8 = 0
  private let button = NSButton(frame: NSRect(x: 0, y: 0, width: 28, height: 28))
  private var playback: DlnaPlaybackButtons?
  private var onTap: (() -> Void)?
  private var closeObserver: NSObjectProtocol?

  /// Flutter 子窗口通过 setDlnaPin 安装 libmpv 标题栏，原生播放窗口显式传入协议。
  static func install(
    on window: NSWindow, player: Player = .libmpv, onTap: @escaping () -> Void
  ) -> DlnaTitlebarPinControl {
    if let existing = objc_getAssociatedObject(window, &associationKey) as? DlnaTitlebarPinControl {
      existing.onTap = onTap
      return existing
    }
    let control = DlnaTitlebarPinControl()
    control.onTap = onTap
    control.button.isBordered = false
    control.button.imagePosition = .imageOnly
    control.button.target = control
    control.button.action = #selector(tapped)
    let accessory = NSTitlebarAccessoryViewController()
    if player == .airPlay {
      accessory.view = control.button
    } else {
      let playback = DlnaPlaybackButtons(window: window, pin: control.button)
      control.playback = playback
      accessory.view = playback.view
      DlnaPlayerBridgeService.shared.bindPlaybackButtons(playback, fallback: player == .libmpv)
    }
    accessory.layoutAttribute = .right
    window.addTitlebarAccessoryViewController(accessory)
    control.closeObserver = NotificationCenter.default.addObserver(
      forName: NSWindow.willCloseNotification, object: window, queue: .main
    ) { [weak control] _ in
      control?.onTap = nil
      control?.playback?.invalidate()
    }
    objc_setAssociatedObject(window, &associationKey, control, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    return control
  }

  func update(pinned: Bool, pinLabel: String, unpinLabel: String) {
    // 与 Flutter 投屏窗口的 CupertinoIcons.pin / pin_fill 使用同源矢量轮廓。
    let image = NSImage(named: pinned ? "DlnaPinFilled" : "DlnaPin")
    image?.isTemplate = true
    button.image = image
    button.contentTintColor = pinned ? .systemOrange : .secondaryLabelColor
    let label = pinned ? unpinLabel : pinLabel
    button.toolTip = label
    button.setAccessibilityLabel(label)
  }

  @objc private func tapped() { onTap?() }

  deinit {
    if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
  }
}

/// 播放、声音和图钉在同一标题栏按固定顺序排列，不覆盖视频内容。
final class DlnaPlaybackButtons: NSObject {
  let view = NSView(frame: NSRect(x: 0, y: 0, width: 84, height: 28))
  private let transport = NSButton(frame: NSRect(x: 0, y: 0, width: 28, height: 28))
  private let sound = NSButton(frame: NSRect(x: 28, y: 0, width: 28, height: 28))
  private var labels: [String: String] = [:]
  private var keyMonitor: Any?
  private var paused = false
  private var muted = false
  private var enabled = false
  private var generation = 0
  var onAction: ((String, Int) -> Void)?

  init(window: NSWindow, pin: NSButton) {
    super.init()
    for button in [transport, sound] {
      button.isBordered = false
      button.imagePosition = .imageOnly
      button.contentTintColor = .secondaryLabelColor
      button.target = self
      button.action = #selector(tapped(_:))
      view.addSubview(button)
    }
    pin.setFrameOrigin(NSPoint(x: 56, y: 0))
    view.addSubview(pin)
    refresh()
    // 只消费当前播放窗口的无修饰键操作。保留 Command+M 等系统组合键。
    keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak window] event in
      guard let self, let window, window.isKeyWindow, event.window === window,
            window.attachedSheet == nil, !(window.firstResponder is NSTextView),
            event.modifierFlags.intersection([.command, .control, .option, .shift, .function]).isEmpty
      else { return event }
      let button: NSButton
      switch event.charactersIgnoringModifiers?.lowercased() {
      case " ": button = self.transport
      case "m": button = self.sound
      default: return event
      }
      if !event.isARepeat { self.tapped(button) }
      return nil
    }
  }

  func updateLabels(_ labels: [String: String]) {
    self.labels = labels
    refresh()
  }

  func update(generation: Int, enabled: Bool, paused: Bool, muted: Bool) {
    self.generation = generation
    self.enabled = enabled
    self.paused = paused
    self.muted = muted
    refresh()
  }

  private func refresh() {
    configure(transport, symbol: paused ? "play.fill" : "pause.fill", label: labels[paused ? "play" : "pause"])
    configure(sound, symbol: muted ? "speaker.slash.fill" : "speaker.wave.2.fill", label: labels[muted ? "unmute" : "mute"])
  }

  private func configure(_ button: NSButton, symbol: String, label: String?) {
    let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
    button.image = image?.withSymbolConfiguration(.init(pointSize: 14, weight: .medium))
    button.isEnabled = enabled
    button.toolTip = label
    button.setAccessibilityLabel(label)
  }

  /// 把意图交给主窗口串行执行，图标只跟随接收服务确认的状态。
  @objc private func tapped(_ button: NSButton) {
    guard enabled else { return }
    let action = button === transport ? (paused ? "play" : "pause") : (muted ? "unmute" : "mute")
    onAction?(action, generation)
  }

  func invalidate() {
    onAction = nil
    if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
    keyMonitor = nil
  }

  deinit { invalidate() }
}
