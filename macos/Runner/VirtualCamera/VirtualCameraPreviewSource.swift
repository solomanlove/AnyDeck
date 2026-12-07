import CoreMediaIO
import CoreVideo
import Foundation

/// 所有设置窗口共用一个 CMIO source 读端。只在有人预览时订阅，由摄像头工作队列管理。
final class VirtualCameraPreviewSource {
  static let shared = VirtualCameraPreviewSource()
  private var connection: (device: CMIODeviceID, stream: CMIOStreamID, queue: CMSimpleQueue)?
  private var observers: [UUID: (CVPixelBuffer) -> Void] = [:]

  // CMIO 每个进程只保留一份队列回调。合并通知，回调不持有窗口或纹理的裸指针。
  private static let readable: DispatchSourceUserDataAdd = {
    let event = DispatchSource.makeUserDataAddSource(queue: VirtualCameraCoordinator.shared.workQueue)
    event.setEventHandler { shared.deliverLatest() }
    event.resume()
    return event
  }()

  func subscribe(_ token: UUID, onFrame: @escaping (CVPixelBuffer) -> Void) throws {
    if connection == nil {
      let camera = VirtualCameraSink()
      guard camera.discover() else { throw VirtualCameraFailure("virtualCameraPreviewUnavailable") }
      let stream = camera.source
      var retained: Unmanaged<CMSimpleQueue>?
      let status = CMIOStreamCopyBufferQueue(stream, { _, _, _ in
        VirtualCameraPreviewSource.readable.add(data: 1)
      }, nil, &retained)
      let queue = retained?.takeRetainedValue()
      guard status == noErr, let queue else {
        unregister(stream)
        throw VirtualCameraFailure("virtualCameraPreviewUnavailable")
      }
      guard CMIODeviceStartStream(camera.device, stream) == noErr else {
        unregister(stream)
        _ = latest(in: queue)
        throw VirtualCameraFailure("virtualCameraPreviewUnavailable")
      }
      connection = (camera.device, stream, queue)
    }
    observers[token] = onFrame
  }

  func unsubscribe(_ token: UUID) {
    guard observers.removeValue(forKey: token) != nil, observers.isEmpty, let active = connection else { return }
    connection = nil
    CMIODeviceStopStream(active.device, active.stream)
    unregister(active.stream)
    _ = latest(in: active.queue)
  }

  private func unregister(_ stream: CMIOStreamID) {
    var retained: Unmanaged<CMSimpleQueue>?
    CMIOStreamCopyBufferQueue(stream, nil, nil, &retained)
    _ = retained?.takeRetainedValue()
  }

  /// 队列有积压时释放旧帧，只交付扩展最终发布的最新像素，保留实际方向和留边。
  private func latest(in queue: CMSimpleQueue) -> CVPixelBuffer? {
    var image: CVPixelBuffer?
    for _ in 0..<CMSimpleQueueGetCount(queue) {
      guard let pointer = CMSimpleQueueDequeue(queue) else { break }
      let sample = Unmanaged<CMSampleBuffer>.fromOpaque(pointer).takeRetainedValue()
      image = CMSampleBufferGetImageBuffer(sample)
    }
    return image
  }

  private func deliverLatest() {
    guard let active = connection, let image = latest(in: active.queue) else { return }
    for receive in observers.values { receive(image) }
  }
}
