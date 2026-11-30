import SwiftUI
import AVKit
import AVFoundation
import PDFKit

// MARK: - 可播放的东西：课 / 百科集 / 儿歌

enum PlayTarget: Identifiable {
    case lesson(Lesson)
    case episode(Episode)
    case rhyme(Rhyme)

    var id: String {
        switch self {
        case .lesson(let l): return l.id
        case .episode(let e): return e.id
        case .rhyme(let r): return r.id
        }
    }

    var title: String {
        switch self {
        case .lesson(let l): return l.displayName
        case .episode(let e): return e.displayName
        case .rhyme(let r): return r.title
        }
    }

    var subtitle: String {
        switch self {
        case .lesson: return "视频课 · 约 7–15 分钟"
        case .episode: return "百科视频 · 约 10 分钟"
        case .rhyme: return "英语儿歌 · 约 2 分钟"
        }
    }

    var accentColor: Color {
        switch self {
        case .lesson(let l): return l.subject.color
        case .episode: return Subject.encyclopedia.color
        case .rhyme: return Subject.english.color
        }
    }

    var symbol: String {
        switch self {
        case .lesson(let l): return l.subject.symbol
        case .episode: return Subject.encyclopedia.symbol
        case .rhyme: return "music.note"
        }
    }

    /// 要打开的网盘文件夹路径
    func folderPath(root: String) -> String {
        switch self {
        case .lesson(let l):
            return Catalog.weekFolderPath(root: root, subject: l.subject, level: l.level, week: l.week)
        case .episode(let e):
            return Catalog.encyclopediaTopicPath(root: root, topic: e.topic)
        case .rhyme:
            return Catalog.rhymesPath(root: root)
        }
    }

    /// 在文件夹里找这个文件的办法（按文件名的第一段判断）
    func matchesFileName(_ name: String) -> Bool {
        let firstPart = name.split(separator: ".").first.map(String.init) ?? ""
        switch self {
        case .lesson(let l):
            return name == l.fileName
        case .episode(let e):
            return firstPart == String(e.index)
        case .rhyme(let r):
            return firstPart == String(format: "%02d", r.index)
        }
    }

    /// 网页方式备用时，尽量自动点开的文件名（不知道确切文件名时为 nil）
    var autoOpenFileName: String? {
        switch self {
        case .lesson(let l):
            return l.fileName
        case .episode(let e):
            guard let known = Catalog.knownEpisodeTitles[e.topic]?[e.index] else { return nil }
            return "\(e.index).\(known).mp4"
        case .rhyme(let r):
            guard let known = Catalog.knownRhymeTitles[r.index] else { return nil }
            return "\(String(format: "%02d", r.index)).\(known).mp4"
        }
    }

    /// 看完后的复习类型
    var review: ReviewKind {
        switch self {
        case .lesson(let l):
            switch l.subject {
            case .english: return .wordCards(level: l.level)
            case .thinking:
                if l.level == 1 { return .thinkingS1(week: l.week) }
                return .plain
            default: return .plain
            }
        default: return .plain
        }
    }
}

enum ReviewKind {
    case wordCards(level: Int)
    case thinkingS1(week: Int)
    case plain
}

extension ProgressStore {
    /// 下一集没看完的百科（按主题顺序找）
    func nextEpisode() -> Episode? {
        for (topic, count) in Catalog.encyclopediaTopics {
            for index in 1...count {
                let episode = Episode(topic: topic, index: index, title: Catalog.episodeTitle(topic: topic, index: index))
                if !completed.contains(episode.id) { return episode }
            }
        }
        return nil
    }
}

// MARK: - 播放页：看视频 → 复习 → 打卡

struct LessonPlayerView: View {
    let target: PlayTarget
    @EnvironmentObject var progress: ProgressStore
    @EnvironmentObject var settings: AppSettings
    @Environment(\.dismiss) var dismiss

    @State private var stage: Stage = .watching
    @State private var loadState: VideoLoadState = .loading
    @State private var useWebFallback = false

    enum Stage { case watching, reviewing, done }

    enum VideoLoadState {
        case loading
        case ready(URL, String)
        case failed(String)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                switch stage {
                case .watching:
                    watchingView
                case .reviewing:
                    ReviewView(target: target) { stage = .done }
                case .done:
                    DoneView(target: target) { dismiss() }
                }
            }
            .navigationTitle(target.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("退出") { dismiss() }
                }
            }
        }
    }

    private var watchingView: some View {
        VStack(spacing: 0) {
            Group {
                if useWebFallback {
                    if let url = Catalog.baiduFolderURL(path: target.folderPath(root: settings.baiduRoot)) {
                        BaiduWebView(url: url, autoOpenFileName: target.autoOpenFileName) {
                            // 网页里视频播完了，自动进复习
                            stage = .reviewing
                        }
                    } else {
                        Text("打不开这个文件夹，检查一下网盘路径。")
                            .padding()
                    }
                } else {
                    switch loadState {
                    case .loading:
                        VStack(spacing: 16) {
                            ProgressView()
                            Text("正在打开视频…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    case .ready(let url, let bduss):
                        NativeVideoPlayer(url: url, bduss: bduss, onEnded: {
                            stage = .reviewing
                        }, onFailed: {
                            loadState = .failed("这个视频播不起来，可以试试网页方式。")
                        })
                    case .failed(let message):
                        VStack(spacing: 16) {
                            Text(message)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            Button("重试") { loadVideo() }
                                .font(.headline)
                            Button("用百度网页打开") { useWebFallback = true }
                                .font(.subheadline)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding()
                    }
                }
            }
            VStack(spacing: 12) {
                Text("看完会自动进复习")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("看完了，去复习") {
                    stage = .reviewing
                }
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(target.accentColor)
                .clipShape(RoundedRectangle(cornerRadius: 16))
            }
            .padding()
            .background(Color(.systemBackground))
        }
        .onAppear { loadVideo() }
    }

    /// 直接拿视频的直链，不经过百度网页
    private func loadVideo() {
        loadState = .loading
        useWebFallback = false
        BaiduAPI.bduss { cookie in
            guard let bduss = cookie else {
                loadState = .failed("还没登录百度网盘，先去“我的”里登录。")
                return
            }
            BaiduAPI.resolveFile(folder: target.folderPath(root: settings.baiduRoot), match: target.matchesFileName, bduss: bduss) { result in
                switch result {
                case .success(let url):
                    loadState = .ready(url, bduss)
                case .failure(let error):
                    loadState = .failed(error.localizedDescription)
                }
            }
        }
    }
}

// MARK: - 手机自带的播放器（直接播直链）

struct NativeVideoPlayer: UIViewControllerRepresentable {
    let url: URL
    let bduss: String
    let onEnded: () -> Void
    let onFailed: () -> Void

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        // 直链本身带签名；Cookie 用字符串 key 传（AVURLAssetHTTPHeaderFieldsKey 这个常量在部分 SDK 里 Swift 找不到，写字符串效果一样）
        let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": ["Cookie": "BDUSS=\(bduss)"]])
        let item = AVPlayerItem(asset: asset)
        let player = AVPlayer(playerItem: item)
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = true
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Coordinator.itemDidEnd(_:)), name: .AVPlayerItemDidPlayToEndTime, object: item)
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Coordinator.itemFailed(_:)), name: .AVPlayerItemFailedToPlayToEndTime, object: item)
        player.play()
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onEnded: onEnded, onFailed: onFailed)
    }

    final class Coordinator: NSObject {
        let onEnded: () -> Void
        let onFailed: () -> Void

        init(onEnded: @escaping () -> Void, onFailed: @escaping () -> Void) {
            self.onEnded = onEnded
            self.onFailed = onFailed
        }

        @objc func itemDidEnd(_ note: Notification) { onEnded() }
        @objc func itemFailed(_ note: Notification) { onFailed() }
    }
}

// MARK: - 复习页

struct PDFTarget: Identifiable {
    let id = UUID()
    let title: String
    let folder: String
    let fileName: String
}

struct ReviewView: View {
    let target: PlayTarget
    let onDone: () -> Void
    @EnvironmentObject var progress: ProgressStore
    @EnvironmentObject var settings: AppSettings
    @State private var wordGroup: String?
    @State private var pdfTarget: PDFTarget?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 12) {
                    Image("ZebraMascot")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 56, height: 56)
                        .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("复习时间")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                        Text(target.title)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                switch target.review {
                case .wordCards:
                    Text("读一读下面的单词卡，认识的就大声读出来吧。")
                        .font(.headline)
                    ForEach(Catalog.wordCardAgeGroups, id: \.self) { group in
                        ReviewMaterialButton(title: group + "单词卡", subtitle: "图片单词卡 · 点开直接看") {
                            wordGroup = group
                        }
                    }
                case .thinkingS1(let week):
                    Text("这节课的配套练习在这里，看一看、做一做。")
                        .font(.headline)
                    if week <= 32 {
                        let unit = (week - 1) / 4 + 1
                        ReviewMaterialButton(title: "第\(unit)单元练习", subtitle: "配套 PDF · 点开直接看") {
                            pdfTarget = PDFTarget(title: "第\(unit)单元练习", folder: settings.baiduRoot + "/斑马思维/斑马思维S1", fileName: "第\(unit)单元.pdf")
                        }
                    }
                    let month = (week - 1) / 12 + 1
                    ReviewMaterialButton(title: "S1第\(month)月练习", subtitle: "配套 PDF · 点开直接看") {
                        pdfTarget = PDFTarget(title: "S1第\(month)月练习", folder: settings.baiduRoot + "/斑马思维/斑马思维S1", fileName: "S1第\(month)月.pdf")
                    }
                case .plain:
                    Text("想一想这节课学到了什么，跟爸爸妈妈讲一讲吧。")
                        .font(.headline)
                        .padding()
                        .frame(maxWidth: .infinity)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                }

                Button("复习完了，打卡") {
                    progress.complete(target.id)
                    onDone()
                }
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(target.accentColor)
                .clipShape(RoundedRectangle(cornerRadius: 16))
            }
            .padding()
        }
        .sheet(isPresented: Binding(get: { wordGroup != nil }, set: { if !$0 { wordGroup = nil } })) {
            if let group = wordGroup {
                WordCardGalleryView(ageGroup: group)
            }
        }
        .sheet(item: $pdfTarget) { target in
            PDFReviewView(target: target)
        }
    }
}

// MARK: - 单词卡：直接显示图片，左右滑着看

struct WordCardGalleryView: View {
    let ageGroup: String
    @EnvironmentObject var settings: AppSettings
    @Environment(\.dismiss) var dismiss
    @State private var state: GalleryState = .loading
    @State private var selection = 0

    enum GalleryState {
        case loading
        case ready([URL], String)
        case failed(String)
    }

    var body: some View {
        NavigationStack {
            Group {
                switch state {
                case .loading:
                    VStack(spacing: 16) {
                        ProgressView()
                        Text("正在打开单词卡…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                case .ready(let urls, let bduss):
                    ZStack(alignment: .bottom) {
                        TabView(selection: $selection) {
                            ForEach(urls.indices, id: \.self) { index in
                                WordCardImage(url: urls[index], bduss: bduss)
                                    .tag(index)
                            }
                        }
                        .tabViewStyle(.page(indexDisplayMode: .automatic))
                        Text("\(selection + 1) / \(urls.count)")
                            .font(.caption)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.5))
                            .clipShape(Capsule())
                            .padding(.bottom, 8)
                    }
                case .failed(let message):
                    VStack(spacing: 16) {
                        Text(message)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("重试") { load() }
                            .font(.headline)
                    }
                    .padding()
                }
            }
            .navigationTitle(ageGroup + "单词卡")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear { load() }
        }
    }

    private func load() {
        state = .loading
        BaiduAPI.bduss { cookie in
            guard let bduss = cookie else {
                state = .failed("还没登录百度网盘，先去“我的”里登录。")
                return
            }
            BaiduAPI.resolveImages(folder: Catalog.wordCardPath(root: settings.baiduRoot, ageGroup: ageGroup), bduss: bduss) { result in
                switch result {
                case .success(let urls):
                    if urls.isEmpty {
                        state = .failed("这个文件夹里没有单词卡图片。")
                    } else {
                        state = .ready(urls, bduss)
                    }
                case .failure(let error):
                    state = .failed(error.localizedDescription)
                }
            }
        }
    }
}

struct WordCardImage: View {
    let url: URL
    let bduss: String
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else if failed {
                Text("这张打不开")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .onAppear { load() }
    }

    private func load() {
        var request = URLRequest(url: url)
        request.setValue("BDUSS=\(bduss)", forHTTPHeaderField: "Cookie")
        URLSession.shared.dataTask(with: request) { data, _, _ in
            DispatchQueue.main.async {
                if let data = data, let loaded = UIImage(data: data) {
                    image = loaded
                } else {
                    failed = true
                }
            }
        }.resume()
    }
}

// MARK: - 配套 PDF：直接显示，不经过百度网页

struct PDFReviewView: View {
    let target: PDFTarget
    @EnvironmentObject var settings: AppSettings
    @Environment(\.dismiss) var dismiss
    @State private var state: PDFState = .loading

    enum PDFState {
        case loading
        case ready(PDFDocument)
        case failed(String)
    }

    var body: some View {
        NavigationStack {
            Group {
                switch state {
                case .loading:
                    VStack(spacing: 16) {
                        ProgressView()
                        Text("正在打开练习…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                case .ready(let document):
                    PDFKitView(document: document)
                case .failed(let message):
                    VStack(spacing: 16) {
                        Text(message)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("重试") { load() }
                            .font(.headline)
                    }
                    .padding()
                }
            }
            .navigationTitle(target.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear { load() }
        }
    }

    private func load() {
        state = .loading
        BaiduAPI.bduss { cookie in
            guard let bduss = cookie else {
                state = .failed("还没登录百度网盘，先去“我的”里登录。")
                return
            }
            BaiduAPI.resolveFile(folder: target.folder, match: { $0 == target.fileName }, bduss: bduss) { result in
                switch result {
                case .failure(let error):
                    state = .failed(error.localizedDescription)
                case .success(let url):
                    var request = URLRequest(url: url)
                    request.setValue("BDUSS=\(bduss)", forHTTPHeaderField: "Cookie")
                    URLSession.shared.dataTask(with: request) { data, _, _ in
                        DispatchQueue.main.async {
                            if let data = data, let document = PDFDocument(data: data) {
                                state = .ready(document)
                            } else {
                                state = .failed("这个 PDF 打不开，点重试再试一次。")
                            }
                        }
                    }.resume()
                }
            }
        }
    }
}

struct PDFKitView: UIViewRepresentable {
    let document: PDFDocument

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = document
        view.autoScales = true
        return view
    }

    func updateUIView(_ uiView: PDFView, context: Context) {}
}

struct ReviewMaterialButton: View {
    let title: String
    let subtitle: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Image(systemName: "doc.text.fill")
                    .font(.title2)
                    .foregroundStyle(Color(red: 0.95, green: 0.60, blue: 0.10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(.secondary)
            }
            .padding()
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 完成页

struct DoneView: View {
    let target: PlayTarget
    let onClose: () -> Void
    @EnvironmentObject var progress: ProgressStore

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Text("⭐")
                .font(.system(size: 90))
            Text("太棒了！")
                .font(.system(size: 30, weight: .bold, design: .rounded))
            Text("\(target.title) 学完啦\n又得一颗小星星")
                .font(.headline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Text("一共 \(progress.stars) 颗星星")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color.yellow.opacity(0.2))
                .clipShape(Capsule())
            Spacer()
            Button("回到今日") {
                onClose()
            }
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(target.accentColor)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .padding()
        }
    }
}
