import Foundation

/// Finder 预览的本地化资源随扩展分发，独立于 Flutter 引擎。
private final class PreviewResources: NSObject {}
func previewText(_ key: String) -> String {
    Bundle(for: PreviewResources.self).localizedString(forKey: key, value: nil, table: nil)
}

/// 顺序与 AnyDeck 本地 APK 详情页一致，零条目也能切换查看。
enum PreviewTab: String, CaseIterable, Identifiable {
    case install, libs, services, activities, receivers, providers, permissions, metadata, dex, signatures
    var id: Self { self }
}

struct PreviewRow {
    let title: String
    let details: String

    init(_ fields: [String: Any]) {
        let name = fields["name"] as? String ?? ""
        let label = fields["label"] as? String ?? ""
        title = label.isEmpty || label.hasPrefix("@") ? name : label
        var lines = title != name && !name.isEmpty ? [name] : []
        for key in fields.keys.sorted() where !["name", "icon", "label", "rawIcon"].contains(key) {
            if let value = fields[key] { lines.append("\(key): \(value)") }
        }
        details = lines.joined(separator: "\n")
    }

    func matches(_ query: String) -> Bool {
        query.isEmpty || title.localizedCaseInsensitiveContains(query) || details.localizedCaseInsensitiveContains(query)
    }
}

/// Rust 提供包内字段，文件路径与大小取自 Finder 实际传入的文件。
struct PreviewDocument {
    let url: URL
    let byteCount: Int
    let name: String
    let version: String
    let packageName: String
    let abis: String
    let minSDK: String
    let targetSDK: String
    let maxSDK: String
    let icon: Data?
    let split: Bool
    let debuggable: Bool
    let warnings: [String]
    let sections: [PreviewTab: [PreviewRow]]

    init(json: [String: Any], url: URL, byteCount: Int) {
        self.url = url
        self.byteCount = byteCount
        let package = json["packageName"] as? String ?? ""
        packageName = package
        let label = json["label"] as? String ?? ""
        name = !label.isEmpty && !label.hasPrefix("@") ? label : (package.isEmpty ? url.lastPathComponent : package)
        version = Self.formatVersion(name: json["versionName"] as? String, code: json["versionCode"] as? String)
        abis = json["abis"] as? String ?? ""
        minSDK = Self.formatSDK(json["minSdk"] as? String)
        targetSDK = Self.formatSDK(json["targetSdk"] as? String)
        maxSDK = Self.formatSDK(json["maxSdk"] as? String)
        icon = (json["icon"] as? String).flatMap { Data(base64Encoded: $0) }
        split = json["split"] as? Bool == true
        debuggable = json["debuggable"] as? Bool == true
        warnings = (json["warnings"] as? [String] ?? []).map { message in
            let key = String(message.prefix { $0 != ":" })
            return previewText(key)
        }
        var rows: [PreviewTab: [PreviewRow]] = [:]
        for tab in PreviewTab.allCases where tab != .install {
            rows[tab] = (json[tab.rawValue] as? [[String: Any]] ?? []).map(PreviewRow.init)
        }
        sections = rows
    }

    /// 与 Flutter 的 formatAppDetailVersion 保持一致，包括缺失版本与已有 V 前缀的包。
    private static func formatVersion(name: String?, code: String?) -> String {
        let name = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let code = code?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let hasCode = !code.isEmpty && code.lowercased() != "null"
        guard !name.isEmpty && name.lowercased() != "null" else {
            return hasCode && code != "0" ? code : previewText("missing")
        }
        let version = name.lowercased().hasPrefix("v") ? "v" + name.dropFirst() : "v" + name
        return hasCode ? "\(version)（\(code)）" : version
    }

    // 与 AndroidVersionHelper 的展示约定相同，未知 API 仍保留原始值。
    private static func formatSDK(_ value: String?) -> String {
        guard let raw = value, !raw.isEmpty else { return "" }
        guard let api = Int(raw) else { return raw }
        let versions = ["", "1.0", "1.1", "1.5", "1.6", "2.0", "2.0.1", "2.1", "2.2", "2.3", "2.3.3",
                        "3.0", "3.1", "3.2", "4.0", "4.0.3", "4.1", "4.2", "4.3", "4.4", "4.4W",
                        "5.0", "5.1", "6.0", "7.0", "7.1", "8.0", "8.1", "9", "10", "11", "12",
                        "12L", "13", "14", "15", "16", "17"]
        return api > 0 && api < versions.count ? "Android \(versions[api]) (API \(api))" : "API \(api)"
    }
}
