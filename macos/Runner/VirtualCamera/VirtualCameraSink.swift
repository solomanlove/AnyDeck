import Foundation
import CoreMedia
import CoreMediaIO

/// Host 只向固定 UID 的 sink 写帧；通过 source 自定义属性读取下游需求。
protocol VirtualCameraOutput: AnyObject {
  func discover() -> Bool
  func demand() -> Int
  func open() throws
  func write(_ sample: CMSampleBuffer) throws -> Bool
  func close()
}

final class VirtualCameraSink: VirtualCameraOutput {
  private(set) var device: CMIODeviceID = 0
  private(set) var source: CMIOStreamID = 0
  private var sink: CMIOStreamID = 0
  private var connection: VirtualCameraSinkQueue?

  private func address(_ selector: UInt32) -> CMIOObjectPropertyAddress {
    CMIOObjectPropertyAddress(mSelector: selector, mScope: UInt32(kCMIOObjectPropertyScopeGlobal),
                              mElement: UInt32(kCMIOObjectPropertyElementMain))
  }
  private func ids(_ object: CMIOObjectID, _ selector: UInt32) -> [UInt32] {
    var property = address(selector), size: UInt32 = 0
    guard CMIOObjectGetPropertyDataSize(object, &property, 0, nil, &size) == noErr,
          size > 0, size <= 4096, size % 4 == 0 else { return [] }
    var values = [UInt32](repeating: 0, count: Int(size) / 4)
    let status = values.withUnsafeMutableBytes {
      CMIOObjectGetPropertyData(object, &property, 0, nil, size, &size, $0.baseAddress)
    }
    return status == noErr ? Array(values.prefix(Int(size) / 4)) : []
  }
  private func string(_ object: CMIOObjectID, _ selector: UInt32) -> String? {
    var property = address(selector)
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard CMIOObjectGetPropertyData(object, &property, 0, nil, size, &size, &value) == noErr,
          let value else { return nil }
    return value.takeRetainedValue() as String
  }
  func discover() -> Bool {
    // 已打开时保持 queue 与 ID 成对；失效由 write/demand 错误触发关闭并重新发现。
    if connection != nil { return true }
    device = 0; source = 0; sink = 0
    for candidate in ids(CMIOObjectID(kCMIOObjectSystemObject), UInt32(kCMIOHardwarePropertyDevices)) {
      guard string(candidate, UInt32(kCMIODevicePropertyDeviceUID)) == AnyDeckCameraContract.deviceUID else { continue }
      device = candidate
      for stream in ids(candidate, UInt32(kCMIODevicePropertyStreams)) {
        // stream ID 由 CoreMediaIO 分配，不依赖枚举顺序或 direction 数字。
        let uid = string(stream, UInt32(kCMIOObjectPropertyName))
        if uid == "AnyDeck Camera Source" { source = stream }
        if uid == "AnyDeck Camera Sink" { sink = stream }
      }
      break
    }
    return device != 0 && source != 0 && sink != 0
  }
  func demand() -> Int {
    guard source != 0 else { return 0 }
    let selector = UInt32(0x646d6e64) // dmnd：与 Extension 的 custom property 一致。
    guard let value = string(source, selector), let count = Int(value) else { return 0 }
    return max(0, count)
  }
  func open() throws {
    guard connection == nil else { return }
    guard discover() else { throw VirtualCameraFailure("virtualCameraUnavailable") }
    connection = try VirtualCameraSinkQueue(device: device, stream: sink)
  }
  func write(_ sample: CMSampleBuffer) throws -> Bool {
    guard let connection else { throw VirtualCameraFailure("virtualCameraQueueFailed") }
    return try connection.write(sample)
  }
  func close() {
    connection = nil
    device = 0; source = 0; sink = 0
  }
  deinit { close() }
}

/// 将写入队列、已启动的 sink 和 CMIO 回调的生命周期绑定在同一次共享上。
final class VirtualCameraSinkQueue {
  typealias CopyBufferQueue = (CMIOStreamID, CMIODeviceStreamQueueAlteredProc?, UnsafeMutableRawPointer?,
                               UnsafeMutablePointer<Unmanaged<CMSimpleQueue>?>) -> OSStatus
  typealias StreamOperation = (CMIODeviceID, CMIOStreamID) -> OSStatus
  private let queue: CMSimpleQueue
  private let stopStream: () -> Void
  private let unregisterCallback: () -> Void
  private var fullSince: TimeInterval?

  init(device: CMIODeviceID, stream: CMIOStreamID,
       copyBufferQueue: @escaping CopyBufferQueue = CMIOStreamCopyBufferQueue,
       start: StreamOperation = CMIODeviceStartStream,
       stop: @escaping StreamOperation = CMIODeviceStopStream) throws {
    func setCallback(_ callback: CMIODeviceStreamQueueAlteredProc?) -> CMSimpleQueue? {
      var retained: Unmanaged<CMSimpleQueue>?
      let status = copyBufferQueue(stream, callback, nil, &retained)
      let queue = retained?.takeRetainedValue()
      return status == noErr ? queue : nil
    }
    // nil 表示注销。有效回调才能取得队列，供帧节奏由协调器控制，回调无需操作帧或访问共享状态。
    guard let queue = setCallback({ _, _, _ in }) else {
      _ = setCallback(nil)
      throw VirtualCameraFailure("virtualCameraQueueFailed")
    }
    let status = start(device, stream)
    guard status == noErr else {
      _ = setCallback(nil)
      // 本扩展拒绝生产者时 CMIO 返回 unimpErr，此时队列已经注册成功。
      throw VirtualCameraFailure(status == unimpErr ? "virtualCameraStreamRejected" : "virtualCameraQueueFailed")
    }
    self.queue = queue
    stopStream = { _ = stop(device, stream) }
    unregisterCallback = { _ = setCallback(nil) }
  }

  func write(_ sample: CMSampleBuffer) throws -> Bool {
    if CMSimpleQueueGetCount(queue) >= CMSimpleQueueGetCapacity(queue) {
      // 保留最新帧在 Rust，满队列直接丢弃本帧，持续堵塞才重建连接。
      let now = ProcessInfo.processInfo.systemUptime
      if let since = fullSince, now - since > 2 { throw VirtualCameraFailure("virtualCameraQueueFailed") }
      if fullSince == nil { fullSince = now }
      return false
    }
    fullSince = nil
    let pointer = Unmanaged.passRetained(sample).toOpaque()
    let status = CMSimpleQueueEnqueue(queue, element: pointer)
    guard status == noErr else {
      Unmanaged<CMSampleBuffer>.fromOpaque(pointer).release()
      throw VirtualCameraFailure("virtualCameraQueueFailed")
    }
    // CMIO 消费队列后释放这份 retain；CMSimpleQueue 自身不管理元素引用。
    return true
  }

  deinit {
    stopStream()
    // 停流后释放还在队列中的帧，再解除这条流上的回调注册。
    while let pointer = CMSimpleQueueDequeue(queue) {
      Unmanaged<CMSampleBuffer>.fromOpaque(pointer).release()
    }
    unregisterCallback()
  }
}
