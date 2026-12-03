import AppKit
import Quartz

/// 直接测试与 Finder 相同的读包入口和控制器，验证连续请求、分包与缺失字段。
@main
struct APKQuickLookTests {
    @MainActor static func main() throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let sample = directory.appendingPathComponent("中文 路径.APK")
        let real = try PreviewReader().read(sample)
        precondition(real.name == "AnyDeck 手机记录" && real.version == "v0.3.0（3）")
        precondition(real.packageName == "com.adbmanage.companion" && real.byteCount > 0)
        precondition(real.minSDK == "Android 8.0 (API 26)" && real.targetSDK == "Android 16 (API 36)")
        precondition(real.sections[.permissions]?.contains { $0.matches("coarse_location") } == true)
        precondition(real.sections[.signatures]?.contains { $0.matches("SHA-256") } == true)
        precondition(real.sections[.services]?.contains { $0.title == "通知共享" } == true)
        precondition(PreviewTab.allCases.prefix(7).map(\.rawValue) ==
            ["install", "libs", "services", "activities", "receivers", "providers", "permissions"])
        let base = try PreviewReader().read(directory.appendingPathComponent("base.apk"))
        precondition(base.abis == "arm64-v8a" && base.sections[.libs]?.count == 1)
        precondition(base.sections[.activities]?.first?.title == "test.anydeck.package.Main")
        precondition(base.sections[.receivers]?.isEmpty == true && !base.split)
        let split = try PreviewReader().read(directory.appendingPathComponent("split.apk"))
        precondition(split.split)
        let partial = PreviewDocument(json: ["packageName": "demo", "targetSdk": "99", "label": "@string/title"],
                                      url: sample, byteCount: 0)
        precondition(partial.name == "demo" && partial.targetSDK == "API 99" && partial.minSDK.isEmpty)

        for (name, code, expected) in [(" V6.4.0 ", "93", "v6.4.0（93）"),
                                      ("v1", "null", "v1"), ("null", "17", "17"),
                                      ("", "0", previewText("missing"))] {
            let model = PreviewDocument(json: ["versionName": name, "versionCode": code],
                                        url: sample, byteCount: 0)
            precondition(model.version == expected)
        }

        do {
            _ = try PreviewReader().read(directory.appendingPathComponent("broken.apk"))
            preconditionFailure("损坏的 APK 应返回错误")
        } catch let error as PreviewReader.Failure { precondition(error.key == "invalidFile") }
        let cancelled = PreviewReader()
        cancelled.cancel()
        do {
            _ = try cancelled.read(sample)
            preconditionFailure("已取消的请求应立即结束")
        } catch let error as CocoaError { precondition(error.code == .userCancelled) }

        // 在同一主线程回合连续发起两次请求，旧结果不能覆盖新视图，两个回调均须完成。
        _ = NSApplication.shared
        let controller = PreviewViewController()
        _ = controller.view
        var results: [Bool] = []
        controller.preparePreviewOfFile(at: sample) { results.append(($0 as? CocoaError)?.code == .userCancelled) }
        controller.preparePreviewOfFile(at: sample) { results.append($0 == nil) }
        let deadline = Date().addingTimeInterval(10)
        while results.count < 2 && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        precondition(results == [true, true])
        precondition(controller.preferredContentSize.width >= 900)
        print("APK Quick Look 原生回归通过")
    }
}
