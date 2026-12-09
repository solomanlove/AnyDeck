import Carbon
import Cocoa

/// 主窗口独占系统热键。仅注册指定组合，不监听其他应用的键盘输入。
final class MainWindowHotKey {
  private weak var window: NSWindow?
  private var handler: EventHandlerRef?
  private var registration: EventHotKeyRef?
  private var current: (code: UInt32, modifiers: UInt32)?
  private var identifier = EventHotKeyID(signature: 0x41444B57, id: 0)

  init(window: NSWindow) {
    self.window = window
    NotificationCenter.default.addObserver(
      self, selector: #selector(stop), name: NSApplication.willTerminateNotification, object: nil)
  }

  deinit {
    stop()
  }

  @objc private func stop() {
    if let registration = registration { UnregisterEventHotKey(registration) }
    if let handler = handler { RemoveEventHandler(handler) }
    registration = nil
    handler = nil
    current = nil
  }

  /// 先尝试注册新组合，系统拒绝时继续保留原来的快捷键。
  func update(_ args: [String: Any]) -> Bool {
    guard args["enabled"] as? Bool == true else {
      stop()
      return true
    }
    guard let code = args["keyCode"] as? UInt32 ?? Self.keyCode(args["character"] as? String)
    else { return false }
    var modifiers: UInt32 = 0
    if args["meta"] as? Bool == true { modifiers |= UInt32(cmdKey) }
    if args["control"] as? Bool == true { modifiers |= UInt32(controlKey) }
    if args["alt"] as? Bool == true { modifiers |= UInt32(optionKey) }
    if args["shift"] as? Bool == true { modifiers |= UInt32(shiftKey) }
    if current?.code == code && current?.modifiers == modifiers { return true }

    if handler == nil {
      var spec = EventTypeSpec(
        eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
      let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
        guard let context = context, let event = event else { return OSStatus(eventNotHandledErr) }
        let owner = Unmanaged<MainWindowHotKey>.fromOpaque(context).takeUnretainedValue()
        var key = EventHotKeyID()
        guard GetEventParameter(event, OSType(kEventParamDirectObject), OSType(typeEventHotKeyID),
          nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
          key.signature == owner.identifier.signature, key.id == owner.identifier.id,
          let window = owner.window else { return OSStatus(eventNotHandledErr) }
        NSApp.unhide(nil)
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        return noErr
      }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
      guard status == noErr else { return false }
    }
    var next = identifier
    next.id &+= 1
    var candidate: EventHotKeyRef?
    guard RegisterEventHotKey(code, modifiers, next, GetApplicationEventTarget(), 0, &candidate)
      == noErr, let candidate = candidate else { return false }
    if let old = registration { UnregisterEventHotKey(old) }
    registration = candidate
    identifier = next
    current = (code, modifiers)
    return true
  }

  /// 可打印字符按当前键盘布局解析，数字优先使用主键区，避免误绑小键盘。
  private static func keyCode(_ character: String?) -> UInt32? {
    guard let character = character else { return nil }
    if let digit = Int(character), (0...9).contains(digit) {
      return [29, 18, 19, 20, 21, 23, 22, 26, 28, 25][digit]
    }
    let source = TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue()
    guard let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
    else { return nil }
    let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue()
    return withExtendedLifetime(source) {
      let layout = UnsafeRawPointer(CFDataGetBytePtr(data)!).assumingMemoryBound(to: UCKeyboardLayout.self)
      for code in UInt16(0)...50 {
        var state: UInt32 = 0
        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let status = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()),
          OptionBits(kUCKeyTranslateNoDeadKeysMask), &state, chars.count, &length, &chars)
        if status == noErr && String(utf16CodeUnits: chars, count: length) == character {
          return UInt32(code)
        }
      }
      return nil
    }
  }
}
