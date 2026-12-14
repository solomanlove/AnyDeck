import Cocoa

/// 命令行测试不抢用户焦点，只在测试窗口模拟 AppKit 的焦点变化。
private final class TestPlayerWindow: NSWindow {
  var focused = false
  override var isKeyWindow: Bool { focused }
}

/// 验证 libmpv 标题栏布局、复用、双语提示、控制和图钉回调。
@main
struct DlnaTitlebarPinTest {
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
    let window = TestPlayerWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 180),
                          styleMask: [.titled], backing: .buffered, defer: false)
    var taps = 0
    let control = DlnaTitlebarPinControl.install(on: window) { taps += 1 }
    let bar = window.titlebarAccessoryViewControllers.last!.view
    let buttons = bar.subviews.compactMap { $0 as? NSButton }
    precondition(buttons.count == 3 && buttons.map { $0.frame.minX } == [0, 28, 56])
    let button = buttons[2]
    precondition(!buttons[0].isEnabled && !buttons[1].isEnabled)
    precondition(DlnaTitlebarPinControl.install(on: window) { taps += 1 } === control)
    precondition(window.titlebarAccessoryViewControllers.count == 1)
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
    playback.updateLabels(["pause": "暂停播放", "mute": "静音"])
    playback.update(generation: 7, enabled: true, paused: false, muted: false)
    precondition(buttons[0].toolTip == "暂停播放" && buttons[1].toolTip == "静音")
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
    playback.updateLabels(["play": "Resume", "unmute": "Unmute"])
    playback.update(generation: 7, enabled: true, paused: true, muted: true)
    precondition(buttons[0].toolTip == "Resume" && buttons[1].toolTip == "Unmute")
    for i in 0...1 {
      precondition(buttons[i].image != nil && buttons[i].image !== images[i])
      buttons[i].performClick(nil)
    }
    precondition(actions == ["pause", "mute", "play", "unmute"])
    window.isReleasedWhenClosed = false
    window.close()
    precondition(playback.onAction == nil)
    print("PASS: DLNA titlebar buttons, pin, labels, reuse and cleanup")
  }
}
