import Foundation
import ImageIO

/// 所有 Engine、私下取景和系统写端共用镜头方向。仅在用户旋转时写入偏好，逐帧读取内存。
final class VirtualCameraRotations {
  static let shared = VirtualCameraRotations()
  private static let preference = "virtualCamera.lensQuarterTurns"
  private static let orientations: [CGImagePropertyOrientation] = [.up, .right, .down, .left]
  private let lock = NSLock()
  private let defaults: UserDefaults
  private var turns: [String: Int]

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    let stored = defaults.dictionary(forKey: Self.preference) as? [String: Int] ?? [:]
    turns = stored.filter { Self.orientations.indices.contains($0.value) }
  }

  /// 同一手机的前后镜头分别记忆。前缀固定，设备连接标识可以包含冒号。
  struct Lens {
    fileprivate let key: String
    init(device: String, front: Bool) { key = (front ? "front:" : "back:") + device }
  }

  func orientation(for lens: Lens) -> CGImagePropertyOrientation {
    lock.lock(); defer { lock.unlock() }
    return Self.orientations[turns[lens.key] ?? 0]
  }

  func rotate(_ lens: Lens, clockwise: Bool) {
    lock.lock(); defer { lock.unlock() }
    let next = ((turns[lens.key] ?? 0) + (clockwise ? 1 : 3)) % 4
    turns[lens.key] = next == 0 ? nil : next
    defaults.set(turns, forKey: Self.preference)
  }
}
