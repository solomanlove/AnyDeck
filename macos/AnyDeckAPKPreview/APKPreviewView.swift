import AppKit
import ImageIO
import SwiftUI

/// Finder 中的 APK 详情。左侧使用真实文件概要，右侧标签按本次快照的条目计数。
struct APKPreviewView: View {
    let document: PreviewDocument
    let reload: () -> Void
    let openInAnyDeck: (@escaping (Error?) -> Void) -> Void
    private let icon: NSImage?
    @State private var tab = PreviewTab.install
    @State private var query = ""
    @State private var opening = false
    @State private var openError = false

    init(document: PreviewDocument, reload: @escaping () -> Void,
         openInAnyDeck: @escaping (@escaping (Error?) -> Void) -> Void) {
        self.document = document
        self.reload = reload
        self.openInAnyDeck = openInAnyDeck
        // 只解码预览尺寸，切换标签、搜索或调整窗口时复用同一图像。
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: 144] as CFDictionary
        if let data = document.icon, let source = CGImageSourceCreateWithData(data as CFData, nil),
           let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) {
            icon = NSImage(cgImage: image, size: .zero)
        } else {
            icon = Bundle(for: PreviewViewController.self)
                .url(forResource: "android_default_app_icon", withExtension: "png").flatMap(NSImage.init(contentsOf:))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(previewText("title")).font(.title2.weight(.medium))
                Spacer()
                Button(action: reload) { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.plain).help(previewText("reload")).accessibilityLabel(previewText("reload"))
            }.padding(.horizontal, 20).frame(height: 52)
            Divider()
            GeometryReader { geometry in
                if geometry.size.width >= 620 {
                    HStack(spacing: 0) {
                        PreviewSummary(document: document, image: icon)
                            .frame(width: min(300, max(215, geometry.size.width * 0.27)))
                        Divider()
                        details
                    }
                } else {
                    VStack(spacing: 0) {
                        PreviewSummary(document: document, image: icon)
                            .frame(height: min(240, geometry.size.height * 0.42))
                        Divider()
                        details
                    }
                }
            }
            Divider()
            HStack(spacing: 12) {
                Image(systemName: "iphone")
                Text(previewText(document.split ? "split" : (openError ? "openFailed" : "chooseDevice")))
                    .font(.callout).foregroundColor(.secondary)
                Spacer(minLength: 0)
                Button {
                    opening = true
                    openError = false
                    openInAnyDeck { error in
                        opening = false
                        openError = error != nil
                    }
                } label: {
                    Label(previewText("openInstall"), systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.borderedProminent).tint(.accentColor)
                .disabled(opening || document.split)
            }.padding(.horizontal, 16).padding(.vertical, 11)
        }
        .accentColor(Color(nsColor: .systemGreen))
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 24) {
                    ForEach(PreviewTab.allCases) { item in
                        let title = previewText(item.rawValue)
                        Button {
                            tab = item
                            query = ""
                        } label: {
                            VStack(spacing: 9) {
                                Text(item == .install ? title : "\(title) (\(document.sections[item]?.count ?? 0))")
                                    .font(.headline).fixedSize()
                                    .foregroundColor(item == tab ? .accentColor : .primary)
                                Capsule().fill(item == tab ? Color.accentColor : Color.clear).frame(height: 3)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(tab == item ? .isSelected : [])
                    }
                }.padding(.horizontal, 20).padding(.top, 13)
            }
            .fixedSize(horizontal: false, vertical: true)
            Divider()
            if tab == .install {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text(previewText("offline")).font(.title2.weight(.semibold))
                        Text(previewText(document.split ? "split" : "installDescription"))
                        ForEach(document.warnings.indices, id: \.self) { index in
                            Text(document.warnings[index]).foregroundColor(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(24)
                }
            } else {
                if tab == .permissions || tab == .signatures {
                    Text(previewText(tab == .permissions ? "permissionNote" : "signatureNote"))
                        .font(.callout).foregroundColor(.secondary).padding([.horizontal, .top], 16)
                }
                TextField(previewText("search"), text: $query)
                    .textFieldStyle(.roundedBorder).padding(12)
                let all = document.sections[tab] ?? []
                let rows = query.isEmpty ? all : all.filter { $0.matches(query) }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if rows.isEmpty {
                            Text(previewText("empty")).foregroundColor(.secondary).padding()
                        }
                        ForEach(rows.indices, id: \.self) { index in
                            let row = rows[index]
                            VStack(alignment: .leading, spacing: 4) {
                                Text(row.title).font(.body.weight(.medium))
                                if !row.details.isEmpty {
                                    Text(row.details).font(.callout).foregroundColor(.secondary)
                                }
                            }.textSelection(.enabled).padding(.vertical, 9)
                            Divider()
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16)
                }.id(tab)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// 概要栏独立滚动，完整的包名和文件路径可复制。图标缺失时使用项目自带的 Android 图标。
private struct PreviewSummary: View {
    let document: PreviewDocument
    let image: NSImage?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    if let image = image {
                        Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                            .frame(width: 66, height: 66).cornerRadius(12)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(document.name).font(.title2.weight(.bold)).textSelection(.enabled)
                        Text(document.version).foregroundColor(.secondary)
                    }
                }
                if !document.abis.isEmpty || document.debuggable {
                    let tags = [document.abis, document.debuggable ? "DEBUG" : ""].filter { !$0.isEmpty }
                    Text(tags.joined(separator: " · ")).font(.caption.weight(.semibold))
                        .foregroundColor(.accentColor).padding(.horizontal, 6).padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.12)).cornerRadius(4)
                }
                Divider()
                field("format", "APK")
                field("package", document.packageName, copyable: true)
                field("minSDK", document.minSDK)
                field("targetSDK", document.targetSDK)
                if !document.maxSDK.isEmpty { field("maxSDK", document.maxSDK) }
                field("fileSize", String(format: "%.2f MB", Double(document.byteCount) / 1_048_576))
                field("path", document.url.path, copyable: true)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
        }.background(Color(nsColor: .controlBackgroundColor))
    }

    private func field(_ key: String, _ value: String, copyable: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(previewText(key)).font(.caption.weight(.medium)).foregroundColor(.secondary)
            HStack(alignment: .top) {
                Text(value.isEmpty ? previewText("missing") : value)
                    .textSelection(.enabled).lineLimit(key == "path" ? 4 : nil).help(value)
                if copyable && !value.isEmpty {
                    Spacer(minLength: 3)
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(value, forType: .string)
                    } label: { Image(systemName: "doc.on.doc") }
                    .buttonStyle(.plain).help(previewText("copy")).accessibilityLabel(previewText("copy"))
                }
            }
        }
    }
}
