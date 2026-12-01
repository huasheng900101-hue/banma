import SwiftUI
import AVKit
import AVFoundation
import PDFKit

// MARK: - 可播放的东西：课 / 百科集 / 儿歌

enum PlayTarget: Identifiable {
    case lesson(Lesson)
    case episode(Episode)
    case rhyme(Rhyme)
    case panda(PandaEpisode)

    var id: String {
        switch self {
        case .lesson(let l): return l.id
        case .episode(let e): return e.id
        case .rhyme(let r): return r.id
        case .panda(let p): return p.id
        }
    }

    var title: String {
        switch self {
        case .lesson(let l): return l.displayName
        case .episode(let e): return e.displayName
        case .rhyme(let r): return r.title
        case .panda(let p): return p.displayName
        }
    }

    var subtitle: String {
        switch self {
        case .lesson: return "视频课 · 约 7–15 分钟"
        case .episode: return "百科视频 · 约 10 分钟"
        case .rhyme: return "英语儿歌 · 约 2 分钟"
        case .panda: return "熊猫博士 · 约 10 分钟"
        }
    }

    var accentColor: Color {
        switch self {
        case .lesson(let l): return l.subject.color
        case .episode: return Subject.encyclopedia.color
        case .rhyme: return Subject.english.color
        case .panda: return Catalog.pandaColor
        }
    }

    var symbol: String {
        switch self {
        case .lesson(let l): return l.subject.symbol
        case .episode: return Subject.encyclopedia.symbol
        case .rhyme: return "music.note"
        case .panda: return "pawprint.fill"
        }
    }

    /// 要打开的网盘文件夹路径（动态找：网盘里的名字经常带前后缀，硬拼不可靠）
    func resolveFolderPath(root: String, token: String, completion: @escaping (Result<String, BaiduAPI.BaiduError>) -> Void) {
        switch self {
        case .lesson(let l):
            BaiduAPI.resolveLessonFolder(root: root, subject: l.subject, level: l.level, week: l.week, token: token, completion: completion)
        case .episode(let e):
            BaiduAPI.resolveEncyclopediaTopicFolder(root: root, topic: e.topic, token: token, completion: completion)
        case .rhyme:
            completion(.success(Catalog.rhymesPath(root: root)))
        case .panda(let p):
            if p.topic.isEmpty {
                completion(.success(Catalog.pandaRootPath(root: root)))
            } else {
                completion(.success(Catalog.pandaTopicPath(root: root, topic: p.topic)))
            }
        }
    }

    /// 在文件夹里找这个文件的办法（按文件名的第一段判断）
    func matchesFileName(_ name: String) -> Bool {
        let firstPart = name.split(separator: ".").first.map(String.init) ?? ""
        switch self {
        case .lesson(let l):
            return name == l.fileName
        case .episode(let e):
            return BaiduAPI.isVideoFile(name) && BaiduAPI.episodeNumber(from: name) == e.index
        case .rhyme(let r):
            return firstPart == String(format: "%02d", r.index)
        case .panda(let p):
            if let fileName = p.fileName { return name == fileName }
            return Catalog.pandaFileNumber(name) == p.index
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
        case .panda(let p):
            return p.fileName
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

    /// 下一集没看完的熊猫博士（按主题顺序找）
    func nextPandaEpisode() -> PandaEpisode? {
        for (topic, indices) in Catalog.pandaTopics {
            for index in indices {
                let fileName: String? = (topic == "25.汽车的小秘密" && index == 0) ? "熊猫博士看世界：汽车的小秘密.mp4" : nil
                let episode = PandaEpisode(topic: topic, index: index, title: index == 0 ? "介绍" : "第\(index)集", fileName: fileName)
                if !completed.contains(episode.id) { return episode }
            }
        }
        return nil
    }

    /// 某个熊猫博士主题看完了几集
    func completedInPandaTopic(_ topic: String) -> Int {
        completed.filter { $0.hasPrefix("panda-\(topic)-") }.count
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
    @State private var resolvedFolder: String?
    /// .ts 走网页播时要自动点开的准确文件名（系统播放器播不了 .ts）。
    @State private var webAutoOpenFileName: String?
    @State private var isLandscape = false

    enum Stage { case watching, reviewing, done }

    enum VideoLoadState {
        case loading
        case ready(URL)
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
            .background(BanmaBackground())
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
                    if let folder = resolvedFolder, let url = Catalog.baiduFolderURL(path: folder) {
                        BaiduWebView(url: url, autoOpenFileName: webAutoOpenFileName ?? target.autoOpenFileName) {
                            // 网页里视频播完了，自动进复习
                            stage = .reviewing
                        }
                    } else {
                        BaiduWebView(url: Catalog.baiduHomeURL, autoOpenFileName: nil) {
                            stage = .reviewing
                        }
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
                    case .ready(let url):
                        NativeVideoPlayer(url: url,
                                          playbackSpeed: settings.playbackSpeed,
                                          startPosition: progress.position(for: target.id) ?? 0,
                                          onEnded: {
                            // 播完了，位置清掉，下次从头看
                            progress.clearPosition(target.id)
                            stage = .reviewing
                        }, onFailed: {
                            loadState = .failed("这个视频播不起来，可以试试网页方式。")
                        }, onPosition: { seconds in
                            progress.savePosition(target.id, seconds)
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
                .banmaGlass(tint: target.accentColor, interactive: true, cornerRadius: 16)
                Button {
                    setLandscape(!isLandscape)
                } label: {
                    Label(isLandscape ? "切回竖屏" : "横屏播放", systemImage: isLandscape ? "rectangle.portrait" : "rectangle.landscape")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
            .padding()
            .background(Color(.systemBackground))
        }
        .onAppear { loadVideo() }
        .onDisappear { if isLandscape { setLandscape(false) } }
    }

    /// 横屏/竖屏切换（手机和 iPad 都能用）：转整个界面，退出播放页时自动回竖屏。
    private func setLandscape(_ landscape: Bool) {
        isLandscape = landscape
        let value = landscape ? UIInterfaceOrientation.landscapeRight.rawValue : UIInterfaceOrientation.portrait.rawValue
        UIDevice.current.setValue(value, forKey: "orientation")
        UIViewController.attemptRotationToDeviceOrientation()
    }

    /// 直接拿视频的直链，不经过百度网页（先动态找到文件夹，再找文件）
    private func loadVideo() {
        loadState = .loading
        useWebFallback = false
        webAutoOpenFileName = nil
        BaiduAPI.validAccessToken { token in
            guard let token = token else {
                loadState = .failed("还没关联百度网盘，先去“我的”里关联。")
                return
            }
            if case .episode(let e) = target {
                BaiduAPI.resolveEpisodeVideo(root: settings.baiduRoot, topic: e.topic, index: e.index, token: token) { result in
                    switch result {
                    case .failure(let error):
                        loadState = .failed(error.localizedDescription)
                    case .success(let (url, fileName, folder)):
                        resolvedFolder = folder
                        finishResolving(url: url, fileName: fileName)
                    }
                }
                return
            }
            target.resolveFolderPath(root: settings.baiduRoot, token: token) { result in
                switch result {
                case .failure(let error):
                    loadState = .failed(error.localizedDescription)
                case .success(let folder):
                    resolvedFolder = folder
                    BaiduAPI.resolveVideoFile(folder: folder, match: target.matchesFileName, token: token) { result in
                        switch result {
                        case .success(let (url, fileName)):
                            finishResolving(url: url, fileName: fileName)
                        case .failure(let error):
                            loadState = .failed(error.localizedDescription)
                        }
                    }
                }
            }
        }
    }

    /// 拿到直链和文件名后：.ts 走百度网页播（系统播放器播不了 .ts），其余直接播。
    private func finishResolving(url: URL, fileName: String) {
        if fileName.lowercased().hasSuffix(".ts") {
            webAutoOpenFileName = fileName
            useWebFallback = true
            loadState = .ready(url)
            return
        }
        loadState = .ready(url)
    }
}

// MARK: - 手机自带的播放器（直接播直链）

struct NativeVideoPlayer: UIViewControllerRepresentable {
    let url: URL
    /// 播放速度（0.75 / 1 / 1.25 / 1.5，设置里调）。
    let playbackSpeed: Double
    /// 上次看到的位置（秒），0 表示从头看。
    let startPosition: Double
    let onEnded: () -> Void
    let onFailed: () -> Void
    /// 播放中定期报位置（调用方记下来，下次接着看）。
    let onPosition: (Double) -> Void

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        // 直链里已经拼上了 access_token，直接就能播，不用再带 Cookie
        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)
        let player = AVPlayer(playerItem: item)
        context.coordinator.player = player
        context.coordinator.onPosition = onPosition
        if startPosition > 0 {
            player.seek(to: CMTime(seconds: startPosition, preferredTimescale: 600))
        }
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = true
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Coordinator.itemDidEnd(_:)), name: .AVPlayerItemDidPlayToEndTime, object: item)
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Coordinator.itemFailed(_:)), name: .AVPlayerItemFailedToPlayToEndTime, object: item)
        // 每 5 秒记一次看到哪了；快播完（剩不到 10 秒）就不记了，播完直接从头
        let interval = CMTime(seconds: 5, preferredTimescale: 600)
        context.coordinator.timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { time in
            let seconds = time.seconds
            guard seconds.isFinite, seconds > 0, !context.coordinator.didEnd else { return }
            if let duration = player.currentItem?.duration.seconds, duration.isFinite, seconds > duration - 10 { return }
            context.coordinator.onPosition?(seconds)
        }
        // 播放前再确认一次音频会话：静音键开了也要有声音（App 启动时也设过一次）
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback)
            try session.setActive(true)
        } catch { }
        player.defaultRate = Float(playbackSpeed)
        player.play()
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {}

    /// 退出播放页时记一下看到哪了（下次接着看）。
    func dismantleUIViewController(_ uiViewController: AVPlayerViewController, coordinator: Coordinator) {
        if let player = coordinator.player, !coordinator.didEnd {
            let seconds = player.currentTime().seconds
            if seconds.isFinite, seconds > 0 {
                if let duration = player.currentItem?.duration.seconds, duration.isFinite, seconds > duration - 10 {
                    // 快播完了就不记了，播完直接从头
                } else {
                    coordinator.onPosition?(seconds)
                }
            }
        }
        if let token = coordinator.timeObserver {
            coordinator.player?.removeTimeObserver(token)
            coordinator.timeObserver = nil
        }
        coordinator.player?.pause()
        NotificationCenter.default.removeObserver(coordinator)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onEnded: onEnded, onFailed: onFailed)
    }

    final class Coordinator: NSObject {
        let onEnded: () -> Void
        let onFailed: () -> Void
        var player: AVPlayer?
        var timeObserver: Any?
        var onPosition: ((Double) -> Void)?
        var didEnd = false

        init(onEnded: @escaping () -> Void, onFailed: @escaping () -> Void) {
            self.onEnded = onEnded
            self.onFailed = onFailed
        }

        @objc func itemDidEnd(_ note: Notification) {
            didEnd = true
            onEnded()
        }
        @objc func itemFailed(_ note: Notification) { onFailed() }
    }
}

// MARK: - 复习页

/// 思维 S1 的配套 PDF 种类（文件夹动态找，见 BaiduAPI.resolveThinkingPDF）
enum ThinkingPDFKind {
    case unit(Int)
    case month(Int)
}

struct PDFTarget: Identifiable {
    let id = UUID()
    let title: String
    let kind: ThinkingPDFKind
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
                            pdfTarget = PDFTarget(title: "第\(unit)单元练习", kind: .unit(unit))
                        }
                    }
                    let month = (week - 1) / 12 + 1
                    ReviewMaterialButton(title: "S1第\(month)月练习", subtitle: "配套 PDF · 点开直接看") {
                        pdfTarget = PDFTarget(title: "S1第\(month)月练习", kind: .month(month))
                    }
                case .plain:
                    Text("想一想这节课学到了什么，跟爸爸妈妈讲一讲吧。")
                        .font(.headline)
                        .padding()
                        .frame(maxWidth: .infinity)
                        .banmaGlass(cornerRadius: 16)
                }

                Button("复习完了，打卡") {
                    progress.complete(target.id)
                    onDone()
                }
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .banmaGlass(tint: target.accentColor, interactive: true, cornerRadius: 16)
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
        case ready([URL])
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
                case .ready(let urls):
                    ZStack(alignment: .bottom) {
                        TabView(selection: $selection) {
                            ForEach(urls.indices, id: \.self) { index in
                                WordCardImage(url: urls[index])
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
        BaiduAPI.validAccessToken { token in
            guard let token = token else {
                state = .failed("还没关联百度网盘，先去“我的”里关联。")
                return
            }
            BaiduAPI.resolveWordCardFolder(root: settings.baiduRoot, ageGroup: ageGroup, token: token) { result in
                switch result {
                case .failure(let error):
                    state = .failed(error.localizedDescription)
                case .success(let folder):
                    BaiduAPI.resolveImages(folder: folder, token: token) { result in
                        switch result {
                        case .success(let urls):
                            if urls.isEmpty {
                                state = .failed("这个文件夹里没有单词卡图片。")
                            } else {
                                state = .ready(urls)
                            }
                        case .failure(let error):
                            state = .failed(error.localizedDescription)
                        }
                    }
                }
            }
        }
    }
}

struct WordCardImage: View {
    let url: URL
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
        let request = URLRequest(url: url)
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
        BaiduAPI.validAccessToken { token in
            guard let token = token else {
                state = .failed("还没关联百度网盘，先去“我的”里关联。")
                return
            }
            BaiduAPI.resolveThinkingPDF(root: settings.baiduRoot, kind: target.kind, token: token) { result in
                switch result {
                case .failure(let error):
                    state = .failed(error.localizedDescription)
                case .success(let url):
                    let request = URLRequest(url: url)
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
            .banmaGlass(cornerRadius: 16)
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
                .banmaGlass(tint: Color.yellow.opacity(0.3), cornerRadius: 16)
            Spacer()
            Button("回到今日") {
                onClose()
            }
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .banmaGlass(tint: target.accentColor, interactive: true, cornerRadius: 16)
            .padding()
        }
    }
}
