import Foundation

/// 一个请求持有一份可跨线程取消的状态。Rust 在 ZIP 枚举、资源和组件处理间检查它。
final class PreviewReader {
    private let progress = Progress(totalUnitCount: 1)
    private let deadline = DispatchTime.now() + .seconds(30)
    var isCancelled: Bool { progress.isCancelled }
    func cancel() { progress.cancel() }
    private var shouldStop: Bool { isCancelled || DispatchTime.now() >= deadline }

    struct Failure: LocalizedError {
        let key: String
        var errorDescription: String? { previewText(key) }
    }

    func read(_ url: URL) throws -> PreviewDocument {
        if isCancelled { throw CocoaError(.userCancelled) }
        guard url.isFileURL && url.pathExtension.lowercased() == "apk" else { throw Failure(key: "invalidFile") }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        // 每次重新取 URL，避免 URLResourceValues 的缓存掩盖替换或修改。
        let before = try URL(fileURLWithPath: url.path).resourceValues(forKeys: keys)
        guard before.isRegularFile == true, let size = before.fileSize else { throw Failure(key: "invalidFile") }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let raw = url.withUnsafeFileSystemRepresentation { path in
            anydeck_apk_preview_json(path, { pointer in
                Unmanaged<PreviewReader>.fromOpaque(pointer).takeUnretainedValue().shouldStop
            }, context)
        }
        defer { anydeck_apk_preview_free(raw) }
        if isCancelled { throw CocoaError(.userCancelled) }
        if shouldStop { throw Failure(key: "timeout") }
        let data = Data(bytes: raw, count: strlen(raw))
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure(key: "invalidFile")
        }
        if let error = json["error"] as? String {
            throw Failure(key: ["apkInputLimit", "apkOutputLimit"].contains(error) ? "tooLarge" : "invalidFile")
        }
        let after = try URL(fileURLWithPath: url.path).resourceValues(forKeys: keys)
        guard before.fileSize == after.fileSize, before.contentModificationDate == after.contentModificationDate else {
            throw Failure(key: "fileChanged")
        }
        return PreviewDocument(json: json, url: url, byteCount: size)
    }
}
