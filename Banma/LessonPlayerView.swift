import SwiftUI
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
            // 有的级别文件是 1.mp4，有的补 0 写成 01.mp4（语文 S2 就是），两个都认：
            // 文件名去掉扩展名是纯数字、数字等于课号就行。
            let base = (name as NSString).deletingPathExtension
            return BaiduAPI.isVideoFile(name) && Int(base) == l.number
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

    /// 复习时给爸爸妈妈看的这节课内容要点（只百科和熊猫博士有）
    var outline: [String]? {
        switch self {
        case .episode(let e):
            return Catalog.encyclopediaOutlines[e.topic]
        case .panda(let p):
            return Catalog.pandaOutlines[p.topic]
        default:
            return nil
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
        nextEpisodes(count: 1).first
    }

    /// 接下来没看完的百科（按主题顺序找，最多 count 集）。
    /// 如果手动设了起点，就从起点那集开始找；否则从第一个主题第 1 集开始。
    func nextEpisodes(count: Int) -> [Episode] {
        var all: [Episode] = []
        for (topic, episodeCount) in Catalog.encyclopediaTopics {
            for index in 1...episodeCount {
                all.append(Episode(topic: topic, index: index, title: Catalog.episodeTitle(topic: topic, index: index)))
            }
        }
        let startIndex = startIndex(in: all.map { $0.id }, for: "百科")
        var result: [Episode] = []
        var i = startIndex
        while i < all.count && result.count < count {
            if !completed.contains(all[i].id) { result.append(all[i]) }
            i += 1
        }
        return result
    }

    /// 下一集没看完的熊猫博士（按主题顺序找）
    func nextPandaEpisode() -> PandaEpisode? {
        nextPandaEpisodes(count: 1).first
    }

    /// 接下来没看完的熊猫博士（按主题顺序找，最多 count 集）。
    /// 如果手动设了起点，就从起点那集开始找；否则从第一个主题开始。
    func nextPandaEpisodes(count: Int) -> [PandaEpisode] {
        var all: [PandaEpisode] = []
        for (topic, indices) in Catalog.pandaTopics {
            for index in indices {
                let fileName: String? = (topic == "25.汽车的小秘密" && index == 0) ? "熊猫博士看世界：汽车的小秘密.mp4" : nil
                all.append(PandaEpisode(topic: topic, index: index, title: index == 0 ? "介绍" : "第\(index)集", fileName: fileName))
            }
        }
        let startIndex = startIndex(in: all.map { $0.id }, for: "熊猫博士")
        var result: [PandaEpisode] = []
        var i = startIndex
        while i < all.count && result.count < count {
            if !completed.contains(all[i].id) { result.append(all[i]) }
            i += 1
        }
        return result
    }

    /// 手动设的起点在列表里的位置；没设过或找不到就返回 0。
    private func startIndex(in ids: [String], for subjectKey: String) -> Int {
        guard let startId = startPoints[subjectKey] else { return 0 }
        return ids.firstIndex(of: startId) ?? 0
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
    @State private var resolvedFolder: String?
    /// 这节课的题（v1.6）：打开播放页就提前取，播完有题就先答题；没取到就直接进复习。
    @State private var quiz: LessonQuiz?
    @State private var quizFetchDone = false
    /// 这节课的总时长（秒，服务器事先探到的）：有些视频（.ts）VLC 自己拿不到时长，
    /// 0 表示不知道，播放器里总时长显示 --:--，不显示假的 0:00。
    @State private var knownDuration: Double = 0
    @State private var isLandscape = false
    /// 播放器控制栏现在是不是亮着：iPad 顶栏跟着它一起藏、一起回来。
    @State private var arePlayerControlsVisible = true
    /// iPhone 上是不是已经自动进过一次全屏：只自动进一次，用户自己退出后不再强行进。
    @State private var hasAutoEnteredFullscreen = false

    /// 是不是 iPad：iPad 的播放页是沉浸式全屏；iPhone 一点开课就自动进横屏全屏盖层。
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    enum Stage { case watching, quizzing, reviewing, done }

    enum VideoLoadState: Equatable {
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
                case .quizzing:
                    if let quiz = quiz {
                        QuizView(quiz: quiz, accentColor: target.accentColor) { stage = .reviewing }
                    } else {
                        ReviewView(target: target) { stage = .done }
                    }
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
                    if isPad && stage == .watching {
                        // iPad 看视频时：退出按钮做成玻璃浮在视频上，点按走真正的导航栏，
                        // 不会被播放器那层的手势吃掉（1.4.8 的假顶栏点不动就是这个原因）。
                        Button { dismiss() } label: {
                            Text("退出")
                                .font(.headline)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .banmaGlass(tint: .black.opacity(0.25), interactive: true)
                        }
                    } else {
                        Button("退出") { dismiss() }
                    }
                }
            }
            // iPad 看视频时导航栏不要底色（那条白条就是它），直接浮在视频上；
            // 导航栏还是跟着控制栏一起藏、一起回来，状态栏也一样。
            .toolbar(isPad && stage == .watching && !arePlayerControlsVisible ? .hidden : .visible, for: .navigationBar)
            .toolbarBackground(isPad && stage == .watching ? .hidden : .visible, for: .navigationBar)
            .statusBar(hidden: isPad && stage == .watching && !arePlayerControlsVisible)
        }
        // iPad 看视频时整个播放页走深色，导航栏的课名才是白色，浮在视频上看得清。
        .preferredColorScheme(isPad && stage == .watching ? .dark : nil)
    }

    private var watchingView: some View {
        ZStack(alignment: .top) {
            if isPad {
                Color.black.ignoresSafeArea()
            }
            VStack(spacing: 0) {
                Group {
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
                    if !isLandscape {
                        playerView(url: url, isFullscreen: false)
                    } else {
                        // 全屏时底下这层先空着，真正的播放器在盖层里（共用同一个 url 和进度）
                        Color.black
                    }
                case .failed(let message):
                    VStack(spacing: 16) {
                        Text(message)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("重试") { loadVideo() }
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding()
                }
            }
        }
        }
        .ifPad { $0.ignoresSafeArea().preferredColorScheme(.dark) }
        .onAppear {
            loadVideo()
            prefetchQuiz()
            fetchDuration()
        }
        // iPhone 上一点开课就直接进横屏全屏：视频一取到就自动打开盖层，不用再点全屏按钮。
        // 只自动进一次，用户自己退出全屏后不再强行进（点控制栏的全屏按钮还能再进）。
        .onChange(of: loadState) { _, newValue in
            if case .ready = newValue, !isPad, !hasAutoEnteredFullscreen {
                hasAutoEnteredFullscreen = true
                isLandscape = true
            }
        }
        .onDisappear { if isLandscape { setLandscape(false) } }
        // 全屏盖层：iPhone 上把播放器转 90 度盖满整个屏幕，方向锁定时也能横过来，
        // 不靠转手机方向，所以底下那层先空着、进度共用，关掉盖层就地续看。
        // iPad 不转：屏幕够大，直接按当前方向铺满；转了反而会横过来 90 度。
        // 盖层里也有顶栏（退出 + 课名），透明浮在视频上，跟着控制栏一起藏、一起回来；
        // iPhone 上顶栏和播放器一起转 90 度，横过来看还是在视频顶上。
        .fullScreenCover(isPresented: $isLandscape) {
            if case .ready(let url) = loadState {
                ZStack(alignment: .top) {
                    Color.black.ignoresSafeArea()
                    if isPad {
                        playerView(url: url, isFullscreen: true)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        topBarOverlay
                    } else {
                        // 转 90 度的那层必须居中放：顶对齐的话转完只盖住上面约三分之二，
                        // 下面留大片黑的（1.4.8 的毛病）；包一层铺满全屏的容器居中，转完正好盖满。
                        ZStack {
                            ZStack(alignment: .top) {
                                playerView(url: url, isFullscreen: true)
                                topBarOverlay
                            }
                            .frame(width: UIScreen.main.bounds.height, height: UIScreen.main.bounds.width)
                            .rotationEffect(.degrees(90))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .ignoresSafeArea()
                // iPhone 横屏全屏时，顶部的时间和信号栏（状态栏）也要藏起来，视频铺满整个屏幕；
                // iPad 保持原来的样子（导航栏那套已经在管它了）。
                .statusBar(hidden: !isPad)
            }
        }
    }

    /// 造一个播放器：行内的和全屏盖层里的共用这一份。
    /// isFullscreen=true 的那个，点全屏按钮是退出全屏；播完/播失败时也先把盖层收掉。
    private func playerView(url: URL, isFullscreen: Bool) -> some View {
        VLCPlayerView(url: url,
                      playbackSpeed: settings.playbackSpeed,
                      startPosition: progress.position(for: target.id) ?? 0,
                      volume: settings.playbackVolume,
                      pauseOnBackground: settings.pauseOnBackground,
                      autoHideControls: settings.autoHideControls,
                      onEnded: {
            // 播完了，位置清掉，下次从头看；有题就先答题，没题直接进复习
            progress.clearPosition(target.id)
            if isFullscreen { isLandscape = false }
            finishWatching()
        }, onFailed: {
            if isFullscreen { isLandscape = false }
            loadState = .failed("这个视频播不起来，点重试再试一次。")
        }, onPosition: { seconds in
            progress.savePosition(target.id, seconds)
        }, onFullscreen: {
            isLandscape = !isFullscreen
        }, knownDuration: knownDuration, onControlsVisibilityChanged: { visible in
            arePlayerControlsVisible = visible
        })
    }

    /// 全屏盖层里的顶栏：透明浮在视频上，退出 + 课名；跟控制栏一起自动藏、点一下一起回来。
    /// 退出按钮做成玻璃、垫大一点，点按才稳；课名还是文字（空白处点得穿，点视频能呼出控制栏）。
    private var topBarOverlay: some View {
        ZStack {
            HStack {
                Button { dismiss() } label: {
                    Text("退出")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .banmaGlass(tint: .black.opacity(0.25), interactive: true)
                }
                Spacer()
            }
            Text(target.title)
                .font(.headline)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.7), radius: 4)
                .allowsHitTesting(false)
        }
        .padding(.horizontal, 16)
        .padding(.top, 30)
        .padding(.bottom, 16)
        .opacity(arePlayerControlsVisible ? 1 : 0)
        .animation(.easeInOut(duration: 0.25), value: arePlayerControlsVisible)
    }

    /// 全屏开关：只改状态；iPhone 上全屏画面是另外一层盖上去、转了 90 度的播放器，
    /// iPad 上不转，直接按当前方向铺满。
    /// 以前是让手机转方向（UIDevice.setValue + attemptRotation），在开了方向锁定时没反应，
    /// 所以改成盖一层全屏播放器，锁不锁都能横过来。
    private func setLandscape(_ landscape: Bool) {
        isLandscape = landscape
    }

    /// 问服务器要这节课的总时长：有些视频（.ts）VLC 自己拿不到时长，进度条不动、总时长显示 0:00，
    /// 服务器事先用 ffprobe 探一次就知道了，探过一次就记下来，下次直接拿。
    /// 没配服务器、或者问不到，就还是 0（播放器里显示 --:--），不报错、不卡住。
    private func fetchDuration() {
        let sync = SyncManager.shared
        guard sync.serverAddressConfigured,
              let base = sync.normalizedServerURL(),
              let code = sync.normalizedCode(),
              let url = URL(string: base.absoluteString + "/duration/" + QuizService.quizKey(for: target.id)) else { return }
        var request = URLRequest(url: url)
        request.setValue(code, forHTTPHeaderField: "X-Sync-Code")
        request.timeoutInterval = 20
        URLSession.shared.dataTask(with: request) { data, _, _ in
            guard let data = data,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let seconds = obj["duration"] as? Double, seconds > 0 else { return }
            DispatchQueue.main.async { self.knownDuration = seconds }
        }.resume()
    }

    /// 播完了：有题就先答题，没题（还没生成、或者没配服务器）就直接进复习，不卡住打卡。
    private func finishWatching() {
        if quiz != nil {
            stage = .quizzing
        } else {
            stage = .reviewing
        }
    }

    /// 打开播放页就提前取题：视频要播好几分钟，取题不到一秒，播完时题基本已经在了。
    /// 取题失败也不报错，播完直接进复习，下次打开再取。
    private func prefetchQuiz() {
        guard !quizFetchDone else { return }
        quizFetchDone = true
        QuizService.fetch(lessonId: target.id) { fetched in
            DispatchQueue.main.async {
                self.quiz = fetched
            }
        }
    }

    /// 直接拿视频的直链（先动态找到文件夹，再找文件），用内置播放器播
    private func loadVideo() {
        loadState = .loading
        BaiduAPI.validAccessToken { token in
            guard let token = token else {
                loadState = .failed("还没关联百度网盘，先去设置里关联百度网盘。")
                return
            }
            if case .episode(let e) = target {
                BaiduAPI.resolveEpisodeVideo(root: settings.baiduRoot, topic: e.topic, index: e.index, token: token) { result in
                    switch result {
                    case .failure(let error):
                        loadState = .failed(error.localizedDescription)
                    case .success(let (url, _, folder)):
                        resolvedFolder = folder
                        loadState = .ready(url)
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
                        case .success(let (url, _)):
                            loadState = .ready(url)
                        case .failure(let error):
                            loadState = .failed(error.localizedDescription)
                        }
                    }
                }
            }
        }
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
                    if let outline = target.outline {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("这节课讲了什么（给爸爸妈妈看）")
                                .font(.headline)
                            ForEach(outline, id: \.self) { point in
                                HStack(alignment: .top, spacing: 8) {
                                    Text("•")
                                    Text(point)
                                        .font(.subheadline)
                                }
                            }
                            Text("让孩子讲一讲，讲得对就打卡吧。")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .banmaGlass(cornerRadius: 16)
                    } else {
                        Text("想一想这节课学到了什么，跟爸爸妈妈讲一讲吧。")
                            .font(.headline)
                            .padding()
                            .frame(maxWidth: .infinity)
                            .banmaGlass(cornerRadius: 16)
                    }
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
                state = .failed("还没关联百度网盘，先去设置里关联百度网盘。")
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
                state = .failed("还没关联百度网盘，先去设置里关联百度网盘。")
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
