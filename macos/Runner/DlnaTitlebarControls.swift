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

  // 同一进程的三个播放器共享偏好，各自按窗口焦点决定是否隐藏。
  private static let preferenceChanged = Notification.Name("AnyDeck.receiverTitlebarChanged")
  static var hideOnBlur = true {
    didSet {
      if oldValue != hideOnBlur {
        NotificationCenter.default.post(name: preferenceChanged, object: nil)
      }
    }
  }
  private weak var playerWindow: NSWindow?
  private var titlebarHidden = false
  private var originalTitleVisibility = NSWindow.TitleVisibility.visible
  private static var associationKey: UInt8 = 0
  private let button = NSButton(frame: NSRect(x: 0, y: 0, width: 28, height: 28))
  private var playback: DlnaPlaybackButtons?
  private var windowTitle: DlnaWindowTitle?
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
    if let playback = control.playback {
      control.windowTitle = DlnaWindowTitle(window: window, controls: playback.view)
    }
    control.playerWindow = window
    control.originalTitleVisibility = window.titleVisibility
    let center = NotificationCenter.default
    for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                 NSWindow.willEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
      center.addObserver(control, selector: #selector(refreshTitlebar(_:)), name: name, object: window)
    }
    center.addObserver(control, selector: #selector(refreshTitlebar(_:)),
                       name: preferenceChanged, object: nil)
    if window.isVisible { control.refreshTitlebar() }
    control.closeObserver = NotificationCenter.default.addObserver(
      forName: NSWindow.willCloseNotification, object: window, queue: .main
    ) { [weak control] _ in
      guard let control else { return }
      NotificationCenter.default.removeObserver(control)
      control.onTap = nil
      control.windowTitle?.invalidate()
      control.playback?.invalidate()
    }
    objc_setAssociatedObject(window, &associationKey, control, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    return control
  }

  /// 保留 titled 窗口的聚焦能力，收起时只扣除标题栏占用的高度。
  @objc private func refreshTitlebar(_ event: Notification? = nil) {
    guard let window = playerWindow, !window.styleMask.contains(.fullScreen) else { return }
    let hidden = Self.hideOnBlur && !window.isKeyWindow &&
      event?.name != NSWindow.willEnterFullScreenNotification
    guard hidden != titlebarHidden else { return }
    titlebarHidden = hidden
    let content = window.contentRect(forFrameRect: window.frame)
    if hidden {
      playback?.hideHints()
      window.styleMask.insert(.fullSizeContentView)
    } else {
      window.styleMask.remove(.fullSizeContentView)
    }
    window.titlebarAppearsTransparent = hidden
    window.titleVisibility = hidden ? .hidden : originalTitleVisibility
    for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
      window.standardWindowButton(button)?.isHidden = hidden
    }
    // AppKit 的左右附件即使控制器标记为隐藏，仍可能在透明标题栏上绘制内容。
    for accessory in window.titlebarAccessoryViewControllers {
      accessory.isHidden = hidden
      accessory.view.isHidden = hidden
    }
    window.setFrame(window.frameRect(forContentRect: content), display: true)
    // 恢复时窗口宽度可能未变，先让 AppKit 排好红绿灯和附件，再定位标题。
    if !hidden, let windowTitle {
      window.contentView?.superview?.layoutSubtreeIfNeeded()
      windowTitle.fitTitle()
    }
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

/// 系统标题没有为右侧附件留出宽度。保留完整的 NSWindow.title，
/// 让单行标题相对窗口居中，在两侧按钮之间显示，空间不足时尾部省略。
private final class DlnaWindowTitle: NSView {
  private static let titleFont = NSFont.titleBarFont(ofSize: 0)
  private static let ellipsisWidth = ceil(("…" as NSString).size(withAttributes: [.font: titleFont]).width)
  private let label = NSTextField(labelWithString: "")
  private weak var controls: NSView?
  private var titleObservation: NSKeyValueObservation?

  init(window: NSWindow, controls: NSView) {
    self.controls = controls
    super.init(frame: NSRect(x: 0, y: 0, width: 1, height: controls.frame.height))
    label.font = Self.titleFont
    label.alignment = .center
    label.textColor = .windowFrameTextColor
    label.maximumNumberOfLines = 1
    label.cell?.usesSingleLineMode = true
    label.lineBreakMode = .byTruncatingTail
    addSubview(label)

    window.titleVisibility = .hidden
    let accessory = NSTitlebarAccessoryViewController()
    accessory.layoutAttribute = .left
    accessory.view = self
    window.addTitlebarAccessoryViewController(accessory)
    // AVPlayer 与 libmpv 都会更新原生窗口名称，统一观察以覆盖运行时改名。
    titleObservation = window.observe(\.title, options: [.initial, .new]) { [weak self] window, _ in
      self?.label.stringValue = window.title
      self?.fitTitle()
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(fitTitle(_:)), name: NSWindow.didResizeNotification, object: window)
  }

  @objc func fitTitle(_ notification: Notification? = nil) {
    guard !isHidden, let window, let controls, controls.window === window else { return }
    // 左侧附件恢复后起点可能落在红绿灯下方，统一换算到附件坐标再对称留白。
    let center = convert(NSPoint(x: window.frame.width / 2, y: 0), from: nil).x
    let gap: CGFloat = 6
    let lights = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton]
      .compactMap { window.standardWindowButton($0) }
      .map { $0.convert($0.bounds, to: self).maxX }
    let left = max(0, (lights.max() ?? 0) + gap)
    let right = controls.convert(controls.bounds, to: self).minX - gap
    let available = 2 * min(center - left, right - center)
    let size = label.intrinsicContentSize
    // intrinsicContentSize 不含文本框的左右对齐边距，直接用它会让宽窗口也截断末字。
    let insets = label.alignmentRectInsets
    let padding = insets.left + insets.right
    let width = max(0, min(ceil(size.width) + padding, available))
    // 连省略号都放不下时隐藏标题，避免露出半个字或挤压播放按钮。
    label.isHidden = width < min(Self.ellipsisWidth, size.width) + padding
    let leading = center - width / 2
    setFrameSize(NSSize(width: max(1, leading + width), height: bounds.height))
    label.frame = NSRect(x: leading, y: floor((bounds.height - size.height) / 2),
                         width: width, height: size.height)
  }

  // 标题区域保留系统拖窗和双击行为。
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  func invalidate() {
    titleObservation = nil
    NotificationCenter.default.removeObserver(self)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

/// 播放、声音和图钉在同一标题栏按固定顺序排列，不覆盖视频内容。
final class DlnaPlaybackButtons: NSObject {
  let view = NSView(frame: NSRect(x: 0, y: 0, width: 84, height: 28))
  private let transport = DlnaPlaybackButton(frame: NSRect(x: 0, y: 0, width: 28, height: 28))
  private let sound = DlnaPlaybackButton(frame: NSRect(x: 28, y: 0, width: 28, height: 28))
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

  private func configure(_ button: DlnaPlaybackButton, symbol: String, label: String?) {
    let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
    button.image = image?.withSymbolConfiguration(.init(pointSize: 14, weight: .medium))
    button.isEnabled = enabled
    button.hintText = label
  }

  /// 把意图交给主窗口串行执行，图标只跟随接收服务确认的状态。
  @objc private func tapped(_ button: NSButton) {
    guard enabled else { return }
    let action = button === transport ? (paused ? "play" : "pause") : (muted ? "unmute" : "mute")
    onAction?(action, generation)
  }

  func hideHints() {
    transport.hideHint()
    sound.hideHint()
  }

  func invalidate() {
    onAction = nil
    hideHints()
    if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
    keyMonitor = nil
  }

  deinit { invalidate() }
}

/// 标题栏移入即显示当前操作和快捷键，浮窗未聚焦时也可以查看。
private final class DlnaPlaybackButton: NSButton {
  private var hint: DlnaPlaybackHint?
  var hintText: String? {
    didSet {
      setAccessibilityLabel(hintText)
      if let hint, let hintText, !hintText.isEmpty {
        // 手机控制或语言切换时，鼠标不必离开再移入。
        hint.label.stringValue = hintText
      } else {
        hideHint()
      }
    }
  }

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    addTrackingArea(NSTrackingArea(
      rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeAlways],
      owner: self, userInfo: nil))
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func mouseEntered(with event: NSEvent) {
    guard hint == nil, let hintText, !hintText.isEmpty, let content = window?.contentView else { return }
    // 暂停系统的延迟 Tooltip，避免长时间悬停出现两份相同提示。
    toolTip = nil
    let bubble = DlnaPlaybackHint(frame: .zero)
    bubble.label.stringValue = hintText
    content.addSubview(bubble)
    NSLayoutConstraint.activate([
      bubble.topAnchor.constraint(equalTo: content.topAnchor, constant: 6),
      bubble.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -8),
      bubble.leadingAnchor.constraint(greaterThanOrEqualTo: content.leadingAnchor, constant: 8),
    ])
    hint = bubble
  }

  override func mouseExited(with event: NSEvent) { hideHint() }

  func hideHint() {
    hint?.removeFromSuperview()
    hint = nil
    toolTip = hintText
  }
}

/// 使用系统提示材质适配明暗模式，提示层不接收鼠标事件。
private final class DlnaPlaybackHint: NSVisualEffectView {
  let label = NSTextField(labelWithString: "")

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    material = .toolTip
    blendingMode = .withinWindow
    state = .active
    wantsLayer = true
    layer?.cornerRadius = 6
    layer?.masksToBounds = true
    label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
    label.textColor = .labelColor
    label.lineBreakMode = .byTruncatingTail
    translatesAutoresizingMaskIntoConstraints = false
    label.translatesAutoresizingMaskIntoConstraints = false
    addSubview(label)
    NSLayoutConstraint.activate([
      label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
      label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
      label.topAnchor.constraint(equalTo: topAnchor, constant: 4),
      label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
    ])
  }

  override func hitTest(_ point: NSPoint) -> NSView? { nil }
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
