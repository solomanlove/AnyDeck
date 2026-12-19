import Cocoa

/// 命令行测试不抢用户焦点，只在测试窗口模拟 AppKit 的焦点变化。
private final class TestPlayerWindow: NSWindow {
  var focused = false
  override var isKeyWindow: Bool { focused }
}

/// 验证 libmpv 标题栏布局、复用、双语提示、控制和图钉回调。
@main
struct DlnaTitlebarPinTest {
  /// 以整个窗口为基准，左右按钮宽度不同时也不能偏移或覆盖按钮。
  static func checkPosition(_ window: NSWindow, label: NSTextField, controls: NSView) {
    let frame = label.convert(label.bounds, to: nil)
    let zoom = window.standardWindowButton(.zoomButton)!
    let icons = controls.convert(controls.bounds, to: nil)
    precondition(label.alignment == .center)
    precondition(abs(frame.midX - window.frame.width / 2) <= 0.5, "标题未在窗口居中")
    precondition(frame.minX >= zoom.convert(zoom.bounds, to: nil).maxX + 6)
    precondition(frame.maxX + 6 <= icons.minX && icons.width == 84)
  }

  /// 复现窄屏下标题与播放按钮相交，检查缩放、运行时改名和极窄窗口。
  static func checkTitle(_ window: NSWindow, controls: NSView) {
    let titleView = window.titlebarAccessoryViewControllers.first { $0.layoutAttribute == .left }!.view
    let label = titleView.subviews.compactMap { $0 as? NSTextField }.first!
    let name = window.title
    precondition(window.titleVisibility == .hidden && label.lineBreakMode == .byTruncatingTail)
    precondition(label.maximumNumberOfLines == 1 && label.cell?.usesSingleLineMode == true)

    func check(_ width: CGFloat, truncated: Bool) {
      window.setContentSize(NSSize(width: width, height: 180))
      precondition(!label.isHidden && label.stringValue == window.title)
      checkPosition(window, label: label, controls: controls)
      precondition((label.frame.width < label.cell!.cellSize.width) == truncated)
      precondition(titleView.hitTest(titleView.frame.origin) == nil)
    }
    check(303, truncated: true)
    check(240, truncated: true)
    check(600, truncated: false)
    precondition(window.title == name)
    window.title = "客厅"
    check(303, truncated: false)
    window.title = "欢迎使用 AnyDeck-很长的电脑名-123456789-DLNA"
    check(303, truncated: true)
    window.setContentSize(NSSize(width: 166, height: 180))
    precondition(label.isHidden)
    window.title = name
    check(600, truncated: false)
    check(303, truncated: true)
  }

  static func main() {
    _ = NSApplication.shared
    let catalog = URL(fileURLWithPath: CommandLine.arguments[1])
    for name in ["DlnaPin", "DlnaPinFilled"] {
      let url = catalog.appendingPathComponent("\(name).imageset/\(name).pdf")
      let image = NSImage(contentsOf: url)!
      precondition(image.size == NSSize(width: 16, height: 16))
      precondition(image.representations.first is NSPDFImageRep)
      precondition(image.setName(name))
    }
    let window = TestPlayerWindow(contentRect: NSRect(x: 0, y: 0, width: 303, height: 180),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                  backing: .buffered, defer: false)
    window.title = "AnyDeck-MacBook-DLNA"
    var taps = 0
    let control = DlnaTitlebarPinControl.install(on: window) { taps += 1 }
    let bar = window.titlebarAccessoryViewControllers.first { $0.layoutAttribute == .right }!.view
    let buttons = bar.subviews.compactMap { $0 as? NSButton }
    precondition(buttons.count == 3 && buttons.map { $0.frame.minX } == [0, 28, 56])
    let button = buttons[2]
    precondition(!buttons[0].isEnabled && !buttons[1].isEnabled)
    precondition(DlnaTitlebarPinControl.install(on: window) { taps += 1 } === control)
    precondition(window.titlebarAccessoryViewControllers.count == 2)
    checkTitle(window, controls: bar)
    for pinned in [false, true, false] {
      control.update(pinned: pinned, pinLabel: "置顶窗口", unpinLabel: "取消置顶")
      precondition(button.image === NSImage(named: pinned ? "DlnaPinFilled" : "DlnaPin"))
      precondition(button.image?.isTemplate == true)
      precondition(button.toolTip == (pinned ? "取消置顶" : "置顶窗口"))
      precondition(button.contentTintColor == (pinned ? .systemOrange : .secondaryLabelColor))
    }
    button.performClick(nil)
    precondition(taps == 1)
    let playback = buttons[0].target as! DlnaPlaybackButtons
    var actions: [String] = []
    playback.onAction = { action, generation in
      precondition(generation == 7)
      actions.append(action)
    }
    playback.updateLabels([
      "pause": "暂停播放（空格键）", "play": "继续播放（空格键）",
      "mute": "静音（M）", "unmute": "取消静音（M）",
    ])
    playback.update(generation: 7, enabled: true, paused: false, muted: false)
    precondition(buttons[0].toolTip == "暂停播放（空格键）" && buttons[1].toolTip == "静音（M）")
    // 直接派发移入、移出，检查实际显示的提示及布局，不移动系统鼠标。
    func hover(_ button: NSButton, _ inside: Bool) {
      precondition(button.trackingAreas.contains {
        $0.options.contains([.mouseEnteredAndExited, .activeAlways, .inVisibleRect])
      })
      let event = NSEvent.enterExitEvent(
        with: inside ? .mouseEntered : .mouseExited, location: .zero, modifierFlags: [],
        timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
        trackingNumber: 0, userData: nil)!
      if inside { button.mouseEntered(with: event) } else { button.mouseExited(with: event) }
    }
    func checkHint(_ expected: String?) {
      let content = window.contentView!
      content.layoutSubtreeIfNeeded()
      let hints = content.subviews.compactMap { $0 as? NSVisualEffectView }.filter { $0.material == .toolTip }
      precondition(hints.count == (expected == nil ? 0 : 1))
      guard let hint = hints.first else { return }
      let label = hint.subviews.compactMap { $0 as? NSTextField }.first!
      precondition(label.stringValue == expected && !hint.isHidden)
      precondition(content.bounds.contains(hint.frame) && hint.frame.width > 16 && hint.frame.height > 8)
      precondition(hint.hitTest(NSPoint(x: hint.frame.midX, y: hint.frame.midY)) == nil)
    }
    hover(buttons[0], true)
    checkHint("暂停播放（空格键）")
    precondition(buttons[0].toolTip == nil)
    playback.update(generation: 7, enabled: true, paused: true, muted: false)
    checkHint("继续播放（空格键）")
    hover(buttons[0], false)
    checkHint(nil)
    hover(buttons[1], true)
    checkHint("静音（M）")
    playback.update(generation: 7, enabled: true, paused: false, muted: true)
    checkHint("取消静音（M）")
    playback.updateLabels([
      "play": "Resume (Space)", "pause": "Pause (Space)",
      "mute": "Mute (M)", "unmute": "Unmute (M)",
    ])
    checkHint("Unmute (M)")
    hover(buttons[1], false)
    checkHint(nil)
    precondition(actions.isEmpty && taps == 1)
    playback.update(generation: 7, enabled: true, paused: false, muted: false)
    let images = buttons.prefix(2).map { $0.image! }
    func key(_ text: String, flags: NSEvent.ModifierFlags = [], repeating: Bool = false) {
      let event = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
        windowNumber: window.windowNumber, context: nil, characters: text,
        charactersIgnoringModifiers: text, isARepeat: repeating, keyCode: text == " " ? 49 : 46)!
      NSApp.sendEvent(event)
    }
    key(" ")
    window.focused = true
    key("m", flags: .shift)
    key(" ", repeating: true)
    precondition(actions.isEmpty)
    key(" ")
    key("m")
    precondition(actions == ["pause", "mute"])
    playback.update(generation: 7, enabled: true, paused: true, muted: true)
    precondition(buttons[0].toolTip == "Resume (Space)" && buttons[1].toolTip == "Unmute (M)")
    for i in 0...1 {
      precondition(buttons[i].image != nil && buttons[i].image !== images[i])
      buttons[i].performClick(nil)
    }
    precondition(actions == ["pause", "mute", "play", "unmute"])
    hover(buttons[0], true)
    checkHint("Resume (Space)")
    // 模拟同一 App 内切换窗口，验证偏好即时生效且反复切换不改变视频区域。
    // 左右附件的控制器状态与实际渲染可能不同，直接检查文字和三个按钮的可见性。
    let title = window.titlebarAccessoryViewControllers.first { $0.layoutAttribute == .left }!.view
    let label = title.subviews.compactMap { $0 as? NSTextField }.first!
    func checkVisibility(hidden: Bool) {
      window.contentView?.superview?.layoutSubtreeIfNeeded()
      precondition(label.isHiddenOrHasHiddenAncestor == hidden, "标题可见性异常")
      precondition(buttons.allSatisfy { $0.isHiddenOrHasHiddenAncestor == hidden }, "按钮可见性异常")
      if !hidden { checkPosition(window, label: label, controls: bar) }
    }
    for width: CGFloat in [452, 303, 600] {
      window.setContentSize(NSSize(width: width, height: 260))
      let frame = window.frame
      let video = window.contentView!.frame.size
      window.focused = false
      NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
      checkHint(nil)
      precondition(window.titlebarAppearsTransparent && window.styleMask.contains(.fullSizeContentView))
      precondition(window.standardWindowButton(.closeButton)!.isHidden)
      precondition(window.titlebarAccessoryViewControllers.allSatisfy { $0.isHidden })
      checkVisibility(hidden: true)
      precondition(window.frame.size == video && window.contentView!.frame.size == video)
      DlnaTitlebarPinControl.hideOnBlur = false
      precondition(window.frame == frame && !window.titlebarAppearsTransparent)
      checkVisibility(hidden: false)
      DlnaTitlebarPinControl.hideOnBlur = true
      checkVisibility(hidden: true)
      precondition(window.frame.size == video)
      window.focused = true
      NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
      precondition(window.frame == frame && !window.standardWindowButton(.closeButton)!.isHidden)
      precondition(window.titlebarAccessoryViewControllers.allSatisfy { !$0.isHidden })
      checkVisibility(hidden: false)
    }
    checkTitle(window, controls: bar)
    hover(buttons[0], true)
    window.isReleasedWhenClosed = false
    window.close()
    checkHint(nil)
    precondition(playback.onAction == nil)
    print("PASS: DLNA title truncation, resize, rename, buttons, hover hints, pin, reuse and cleanup")
  }
}
