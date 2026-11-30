import Foundation
import SwiftUI
import UIKit

/// 检查更新：问 GitHub Release 有没有新版，有就直接在 app 里下载 IPA。
/// 注意：iOS 不允许一个 app 直接安装另一个 app，所以下载后用分享面板
/// 打开：选 AltStore / SideStore 安装，或者先存到“文件”再安装。
enum UpdateChecker {

    struct Release: Decodable, Identifiable {
        var id: String { tag_name }
        let tag_name: String
        let body: String?
        let assets: [Asset]

        struct Asset: Decodable {
            let name: String
            let browser_download_url: String
        }

        var version: String {
            tag_name.hasPrefix("v") ? String(tag_name.dropFirst()) : tag_name
        }

        var ipaURL: URL? {
            assets.first { $0.name.hasSuffix(".ipa") }
                .flatMap { URL(string: $0.browser_download_url) }
        }
    }

    enum UpdateError: Error, LocalizedError {
        case badResponse
        case noIPA
        case downloadFailed

        var errorDescription: String? {
            switch self {
            case .badResponse: return "没查到版本信息，稍后再试。"
            case .noIPA: return "新版本里没有安装包。"
            case .downloadFailed: return "下载失败，检查网络再试一次。"
            }
        }
    }

    static let repoLatestURL = URL(string: "https://api.github.com/repos/huasheng900101-hue/banma/releases/latest")!

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    /// 比较版本号：1.2 > 1.1
    static func isNewer(_ version: String, than current: String) -> Bool {
        let a = version.split(separator: ".").compactMap { Int($0) }
        let b = current.split(separator: ".").compactMap { Int($0) }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    /// 查最新版。有新版返回 Release，没有返回 nil。
    static func check(completion: @escaping (Result<Release?, Error>) -> Void) {
        var request = URLRequest(url: repoLatestURL)
        request.setValue("Banma-iOS-App", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, _, error in
            DispatchQueue.main.async {
                if let error = error { completion(.failure(error)); return }
                guard let data = data,
                      let release = try? JSONDecoder().decode(Release.self, from: data) else {
                    completion(.failure(UpdateError.badResponse)); return
                }
                if isNewer(release.version, than: currentVersion) {
                    completion(.success(release))
                } else {
                    completion(.success(nil))
                }
            }
        }.resume()
    }

    /// 下载 IPA 到临时文件，之后用分享面板打开安装。
    static func downloadIPA(from url: URL, completion: @escaping (Result<URL, Error>) -> Void) {
        URLSession.shared.downloadTask(with: url) { location, _, error in
            DispatchQueue.main.async {
                if error != nil { completion(.failure(UpdateError.downloadFailed)); return }
                guard let location = location else {
                    completion(.failure(UpdateError.downloadFailed)); return
                }
                let dest = FileManager.default.temporaryDirectory
                    .appendingPathComponent("Banma-unsigned.ipa")
                try? FileManager.default.removeItem(at: dest)
                do {
                    try FileManager.default.moveItem(at: location, to: dest)
                    completion(.success(dest))
                } catch {
                    completion(.failure(error))
                }
            }
        }.resume()
    }
}

/// 分享面板（下载完的 IPA 从这里打开：AltStore / SideStore 安装，或存到文件）。
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

/// 新版本提示页：版本号、更新内容、下载按钮。
struct UpdateAvailableView: View {
    let release: UpdateChecker.Release
    let onDownload: () -> Void
    let onClose: () -> Void
    @State private var downloading = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Image("ZebraMascot")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 56, height: 56)
                        .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("发现新版本 \(release.version)")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                        Text("当前版本 \(UpdateChecker.currentVersion)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                if let body = release.body, !body.isEmpty {
                    ScrollView {
                        Text(body)
                            .font(.subheadline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 240)
                    .padding()
                    .banmaGlass(cornerRadius: 16)
                }
                Spacer()
                Button {
                    downloading = true
                    onDownload()
                } label: {
                    HStack {
                        if downloading { ProgressView().tint(.white) }
                        Text(downloading ? "正在下载…" : "下载新版本")
                            .font(.headline)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .banmaGlass(tint: Color(red: 0.95, green: 0.60, blue: 0.10), interactive: true, cornerRadius: 16)
                }
                .disabled(downloading)
                Text("下载完会弹出分享面板，在里面选 AltStore 或 SideStore 安装，也可以先存到“文件”。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            .padding()
            .navigationTitle("检查更新")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("以后再说") { onClose() }
                }
            }
        }
    }
}
