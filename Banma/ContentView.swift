import SwiftUI

// MARK: - 入口：五个 Tab

struct ContentView: View {
    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("今日", systemImage: "house.fill") }
            EncyclopediaView()
                .tabItem { Label("百科", systemImage: "globe.asia.australia.fill") }
            PandaView()
                .tabItem { Label("熊猫博士", systemImage: "pawprint.fill") }
            RhymesView()
                .tabItem { Label("儿歌", systemImage: "music.note") }
            ProfileView()
                .tabItem { Label("我的", systemImage: "person.fill") }
        }
        .tint(Color(red: 0.95, green: 0.60, blue: 0.10))
    }
}

// MARK: - 今日

struct HomeView: View {
    @EnvironmentObject var progress: ProgressStore
    @EnvironmentObject var settings: AppSettings
    @State private var playing: PlayTarget?

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 6..<9: return "早上好"
        case 9..<12: return "上午好"
        case 12..<14: return "中午好"
        case 14..<18: return "下午好"
        default: return "晚上好"
        }
    }

    private var dateText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 EEEE"
        return formatter.string(from: Date())
    }

    private var todayTasks: [PlayTarget] {
        var targets: [PlayTarget] = []
        let subjectEnabled: [Subject: Bool] = [
            .english: settings.todayEnglish,
            .reading: settings.todayReading,
            .thinking: settings.todayThinking,
        ]
        for subject in [Subject.english, .reading, .thinking] {
            guard subjectEnabled[subject] == true else { continue }
            for lesson in progress.nextLessons(for: subject, count: settings.lessonsPerDay) {
                targets.append(.lesson(lesson))
            }
        }
        if settings.todayEncyclopedia, let episode = progress.nextEpisode() {
            targets.append(.episode(episode))
        }
        if settings.todayPanda, let panda = progress.nextPandaEpisode() {
            targets.append(.panda(panda))
        }
        return targets
    }

    private var todayDone: Int {
        todayTasks.filter { progress.isComplete($0.id) }.count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // 问候 + 星星
                    HStack(spacing: 14) {
                        Image("ZebraMascot")
                            .resizable()
                            .scaledToFill()
                            .frame(width: 64, height: 64)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(Color.white, lineWidth: 3))
                            .shadow(radius: 4)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(greeting)，哈哈")
                                .font(.system(size: 24, weight: .bold, design: .rounded))
                            Text(dateText + " · 今天也要加油呀")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(spacing: 2) {
                            Text("⭐ \(progress.stars)")
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                            Text("小星星")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal)

                    // 今日任务
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("今日任务")
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                            Spacer()
                            let todayProgressText: String = "完成 \(todayDone)/\(todayTasks.count)"
                            Text(todayProgressText)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        ProgressView(value: Double(todayDone), total: Double(max(todayTasks.count, 1)))
                            .tint(Color(red: 0.95, green: 0.60, blue: 0.10))

                        ForEach(todayTasks) { target in
                            TodayTaskCard(target: target, done: progress.isComplete(target.id)) {
                                playing = target
                            }
                        }
                        if todayTasks.isEmpty {
                            Label("今天的课都学完啦，真棒！", systemImage: "party.popper.fill")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding()
                                .banmaGlass(tint: Color.green.opacity(0.15), cornerRadius: 16)
                        }
                    }
                    .padding(.horizontal)

                    // 快速入口
                    VStack(alignment: .leading, spacing: 12) {
                        Text("去上课")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                            ForEach(Subject.allCases.filter { $0 != .encyclopedia }) { subject in
                                NavigationLink(value: subject) {
                                    SubjectCard(subject: subject)
                                }
                            }
                        }
                    }
                    .padding(.horizontal)
                }
                .padding(.vertical)
            }
            .background(BanmaBackground())
            .navigationTitle("斑马")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Subject.self) { subject in
                LevelBrowserView(subject: subject)
            }
            .navigationDestination(for: WeekRef.self) { ref in
                WeekView(ref: ref)
            }
            .fullScreenCover(item: $playing) { target in
                LessonPlayerView(target: target)
            }
        }
    }
}

struct TodayTaskCard: View {
    let target: PlayTarget
    let done: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(target.accentColor)
                        .frame(width: 52, height: 52)
                    Image(systemName: target.symbol)
                        .font(.title2)
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(target.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(target.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if done {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.green)
                } else {
                    Text("开始")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(target.accentColor)
                        .clipShape(Capsule())
                }
            }
            .padding(12)
            .banmaGlass(interactive: true, cornerRadius: 18)
        }
        .buttonStyle(.plain)
    }
}

struct SubjectCard: View {
    let subject: Subject
    @EnvironmentObject var progress: ProgressStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: subject.symbol)
                .font(.title)
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(subject.color)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            Text(subject.rawValue)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)
            Text(subject.subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
            if subject != .encyclopedia {
                let learnedCount: Int = progress.completedCount(for: subject)
                Text("已学 \(learnedCount) 节")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .banmaGlass(tint: subject.softColor, cornerRadius: 18)
    }
}

// MARK: - 课程浏览：学科 → 级别 → 周 → 节

struct WeekRef: Hashable {
    let subject: Subject
    let level: Int
    let week: Int
}

struct LevelBrowserView: View {
    let subject: Subject
    @State private var level = 1
    @State private var playing: PlayTarget?

    var body: some View {
        VStack(spacing: 16) {
            Picker("级别", selection: $level) {
                ForEach(1...4, id: \.self) { lv in
                    Text("S\(lv)").tag(lv)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)

            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                    ForEach(1...48, id: \.self) { week in
                        NavigationLink(value: WeekRef(subject: subject, level: level, week: week)) {
                            WeekCell(subject: subject, level: level, week: week)
                        }
                    }
                }
                .padding(.horizontal)
            }
        }
        .background(BanmaBackground())
        .navigationTitle("\(subject.rawValue) · S\(level)")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct WeekCell: View {
    let subject: Subject
    let level: Int
    let week: Int
    @EnvironmentObject var progress: ProgressStore

    var body: some View {
        VStack(spacing: 4) {
            Text("第\(week)周")
                .font(.headline)
            let weekDone: Int = progress.completedInWeek(subject: subject, level: level, week: week)
            Text("\(weekDone)/5")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 3) {
                ForEach(1...5, id: \.self) { n in
                    Circle()
                        .fill(progress.isComplete(Lesson(subject: subject, level: level, week: week, number: n).id) ? subject.color : Color.gray.opacity(0.25))
                        .frame(width: 7, height: 7)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .banmaGlass(cornerRadius: 14)
    }
}

struct WeekView: View {
    let ref: WeekRef
    @EnvironmentObject var progress: ProgressStore
    @State private var playing: PlayTarget?

    var body: some View {
        List {
            ForEach(1...5, id: \.self) { number in
                let lesson = Lesson(subject: ref.subject, level: ref.level, week: ref.week, number: number)
                Button {
                    playing = .lesson(lesson)
                } label: {
                    HStack {
                        ZStack {
                            Circle()
                                .fill(ref.subject.softColor)
                                .frame(width: 44, height: 44)
                            Text("\(number)")
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .foregroundStyle(ref.subject.color)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(lesson.displayName)
                                .font(.headline)
                            Text("约 7–15 分钟 · 视频课")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if progress.isComplete(lesson.id) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        } else {
                            Image(systemName: "play.circle.fill")
                                .font(.title2)
                                .foregroundStyle(ref.subject.color)
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(BanmaBackground())
        .navigationTitle("\(ref.subject.rawValue) S\(ref.level) 第\(ref.week)周")
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $playing) { target in
            LessonPlayerView(target: target)
        }
    }
}

// MARK: - 百科

struct TopicRef: Hashable {
    let name: String
}

struct EncyclopediaView: View {
    @EnvironmentObject var progress: ProgressStore

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    ForEach(Catalog.encyclopediaTopics, id: \.name) { topic in
                        NavigationLink(value: TopicRef(name: topic.name)) {
                            VStack(alignment: .leading, spacing: 8) {
                                Image(systemName: "globe.asia.australia.fill")
                                    .font(.title)
                                    .foregroundStyle(.white)
                                    .frame(width: 48, height: 48)
                                    .background(Subject.encyclopedia.color)
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                                Text(topic.name)
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text("\(topic.episodes) 集")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .banmaGlass(tint: Subject.encyclopedia.softColor, cornerRadius: 18)
                        }
                    }
                }
                .padding()
            }
            .background(BanmaBackground())
            .navigationTitle("百科")
            .navigationDestination(for: TopicRef.self) { ref in
                EpisodeListView(topic: ref.name)
            }
        }
    }
}

struct EpisodeListView: View {
    let topic: String
    @EnvironmentObject var progress: ProgressStore
    @State private var playing: PlayTarget?

    private var count: Int {
        guard let entry = Catalog.encyclopediaTopics.first(where: { $0.name == topic }) else { return 12 }
        return entry.episodes
    }

    var body: some View {
        List {
            ForEach(1...count, id: \.self) { index in
                let episode = Episode(topic: topic, index: index, title: Catalog.episodeTitle(topic: topic, index: index))
                Button {
                    playing = .episode(episode)
                } label: {
                    HStack {
                        ZStack {
                            Circle()
                                .fill(Subject.encyclopedia.softColor)
                                .frame(width: 44, height: 44)
                            Text("\(index)")
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .foregroundStyle(Subject.encyclopedia.color)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(episode.title)
                                .font(.headline)
                            Text("约 10 分钟 · 视频")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if progress.isComplete(episode.id) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        } else {
                            Image(systemName: "play.circle.fill")
                                .font(.title2)
                                .foregroundStyle(Subject.encyclopedia.color)
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(BanmaBackground())
        .navigationTitle(topic)
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $playing) { target in
            LessonPlayerView(target: target)
        }
    }
}

// MARK: - 熊猫博士

struct PandaView: View {
    @EnvironmentObject var progress: ProgressStore
    @State private var playing: PlayTarget?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    Button {
                        playing = .panda(PandaEpisode(topic: "", index: 0, title: "百科知识课", fileName: Catalog.pandaIntroFileName))
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "pawprint.fill")
                                .font(.title)
                                .foregroundStyle(.white)
                                .frame(width: 48, height: 48)
                                .background(Catalog.pandaColor)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("先看这个：百科知识课")
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text("熊猫博士看世界 · 介绍视频")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "play.circle.fill")
                                .font(.title2)
                                .foregroundStyle(Catalog.pandaColor)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .banmaGlass(tint: Catalog.pandaColor.opacity(0.14), cornerRadius: 18)
                    }
                    .buttonStyle(.plain)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                        ForEach(Catalog.pandaTopics.indices, id: \.self) { index in
                            let topic = Catalog.pandaTopics[index]
                            NavigationLink(value: topic.name) {
                                VStack(alignment: .leading, spacing: 8) {
                                    Image(systemName: "pawprint.fill")
                                        .font(.title)
                                        .foregroundStyle(.white)
                                        .frame(width: 48, height: 48)
                                        .background(Catalog.pandaColor)
                                        .clipShape(RoundedRectangle(cornerRadius: 14))
                                    Text(Catalog.pandaShortName(topic.name))
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                    let doneCount: Int = progress.completedInPandaTopic(topic.name)
                                    let topicText: String = "\(topic.indices.count) 集 · 已看 \(doneCount)"
                                    Text(topicText)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                                .banmaGlass(tint: Catalog.pandaColor.opacity(0.14), cornerRadius: 18)
                            }
                        }
                    }
                }
                .padding()
            }
            .background(BanmaBackground())
            .navigationTitle("熊猫博士")
            .navigationDestination(for: String.self) { topic in
                PandaEpisodeListView(topic: topic)
            }
            .fullScreenCover(item: $playing) { target in
                LessonPlayerView(target: target)
            }
        }
    }
}

struct PandaEpisodeListView: View {
    let topic: String
    @EnvironmentObject var progress: ProgressStore
    @EnvironmentObject var settings: AppSettings
    @State private var playing: PlayTarget?
    @State private var episodes: [PandaEpisode]?
    @State private var loadError: String?

    var body: some View {
        Group {
            if let episodes = episodes {
                List {
                    ForEach(episodes) { episode in
                        Button {
                            playing = .panda(episode)
                        } label: {
                            HStack {
                                ZStack {
                                    Circle()
                                        .fill(Catalog.pandaColor.opacity(0.14))
                                        .frame(width: 44, height: 44)
                                    Text("\(episode.index)")
                                        .font(.system(size: 20, weight: .bold, design: .rounded))
                                        .foregroundStyle(Catalog.pandaColor)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(episode.title)
                                        .font(.headline)
                                    Text("约 10 分钟 · 视频")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if progress.isComplete(episode.id) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.green)
                                } else {
                                    Image(systemName: "play.circle.fill")
                                        .font(.title2)
                                        .foregroundStyle(Catalog.pandaColor)
                                }
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .background(BanmaBackground())
            } else if let loadError = loadError {
                VStack(spacing: 16) {
                    Text(loadError)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("重试") { load() }
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(BanmaBackground())
                .padding()
            } else {
                VStack(spacing: 16) {
                    ProgressView()
                    Text("正在打开…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(BanmaBackground())
            }
        }
        .navigationTitle(Catalog.pandaShortName(topic))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { load() }
        .fullScreenCover(item: $playing) { target in
            LessonPlayerView(target: target)
        }
    }

    private func load() {
        episodes = nil
        loadError = nil
        BaiduAPI.validAccessToken { token in
            guard let token = token else {
                loadError = "还没关联百度网盘，先去“我的”里关联。"
                return
            }
            BaiduAPI.list(dir: Catalog.pandaTopicPath(root: settings.baiduRoot, topic: topic), token: token) { result in
                switch result {
                case .failure(let error):
                    loadError = error.localizedDescription
                case .success(let entries):
                    let files = entries.filter { !$0.isDirectory && $0.server_filename.lowercased().hasSuffix(".mp4") }
                        .sorted { $0.server_filename < $1.server_filename }
                    if files.isEmpty {
                        loadError = "这个主题里没有视频。"
                    } else {
                        episodes = files.map { entry in
                            PandaEpisode(topic: topic, index: Catalog.pandaFileNumber(entry.server_filename) ?? 0, title: Catalog.pandaDisplayTitle(entry.server_filename), fileName: entry.server_filename)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - 儿歌

struct RhymesView: View {
    @State private var playing: PlayTarget?

    var body: some View {
        NavigationStack {
            List {
                ForEach(1...25, id: \.self) { index in
                    let rhyme = Rhyme(index: index, title: Catalog.rhymeTitle(index: index))
                    Button {
                        playing = .rhyme(rhyme)
                    } label: {
                        HStack {
                            ZStack {
                                Circle()
                                    .fill(Subject.english.softColor)
                                    .frame(width: 44, height: 44)
                                Image(systemName: "music.note")
                                    .foregroundStyle(Subject.english.color)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rhyme.title)
                                    .font(.headline)
                                Text("约 2 分钟 · 英语儿歌")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "play.circle.fill")
                                .font(.title2)
                                .foregroundStyle(Subject.english.color)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(BanmaBackground())
            .navigationTitle("英语儿歌")
            .fullScreenCover(item: $playing) { target in
                LessonPlayerView(target: target)
            }
        }
    }
}

// MARK: - 我的

struct ProfileView: View {
    @EnvironmentObject var progress: ProgressStore
    @EnvironmentObject var settings: AppSettings
    @State private var showLink = false
    @State private var showResetAlert = false
    @State private var showResetAlert2 = false
    @State private var showSettings = false
    @State private var lockPurpose: LockPurpose?

    /// 家长锁要拦住的事：进设置 / 清除学习记录。
    private enum LockPurpose: String, Identifiable {
        case settings, reset
        var id: String { rawValue }
    }
    @State private var rootPath = ""
    @State private var checkingUpdate = false
    @State private var updateAlert: String?
    @State private var availableRelease: UpdateChecker.Release?
    @State private var shareItem: ShareItem?

    private var updateNoteTexts: [String] {
        ReleaseNotes.currentItems.map { item in "· " + item }
    }

    private var encyclopediaCompletedCount: Int {
        progress.completed.filter { $0.hasPrefix("baike-") }.count
    }

    private var pandaCompletedCount: Int {
        progress.completed.filter { $0.hasPrefix("panda-") }.count
    }

    private var starsSection: some View {
        Section("我的星星") {
            HStack {
                Text("⭐ 小星星")
                Spacer()
                Text("\(progress.stars)")
                    .font(.headline)
            }
            ForEach([Subject.english, .reading, .thinking]) { subject in
                HStack {
                    Text(subject.rawValue)
                    Spacer()
                    let learnedCount: Int = progress.completedCount(for: subject)
                    Text("已学 \(learnedCount) / 960 节")
                        .foregroundStyle(.secondary)
                }
            }
            HStack {
                Text("百科")
                Spacer()
                Text("已看 \(encyclopediaCompletedCount) 集")
                    .foregroundStyle(.secondary)
            }
            HStack {
                Text("熊猫博士")
                Spacer()
                Text("已看 \(pandaCompletedCount) 集")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var baiduSection: some View {
        Section("百度网盘") {
            if let name = settings.baiduUsername {
                HStack {
                    Text("已关联")
                    Spacer()
                    Text(name)
                        .foregroundStyle(.secondary)
                }
                Button("取消关联", role: .destructive) {
                    BaiduAPI.logout { settings.baiduUsername = nil }
                }
            } else {
                Button("关联百度网盘") { showLink = true }
            }
            HStack {
                Text("斑马文件夹")
                TextField("/斑马全套", text: $rootPath)
                    .multilineTextAlignment(.trailing)
                    .autocorrectionDisabled()
                    .onChange(of: rootPath) { _, newValue in
                        settings.baiduRoot = newValue.isEmpty ? "/斑马全套" : newValue
                    }
            }
            Text("视频存在你的网盘里。第一次用先去百度网盘开放平台建个应用（免费），把 AppKey 和 SecretKey 填进来，再点关联；文件夹位置如果不一样，在这里改。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var resetSection: some View {
        Section {
            Button("清除学习记录", role: .destructive) {
                if settings.parentalLockEnabled { lockPurpose = .reset }
                else { showResetAlert = true }
            }
        }
    }

    private var updateNotesSection: some View {
        Section("更新内容 · 斑马 \(ReleaseNotes.currentVersion)") {
            ForEach(updateNoteTexts, id: \.self) { text in
                Text(text)
                    .font(.subheadline)
            }
        }
    }

    private var aboutSection: some View {
        Section {
            HStack {
                Text("当前版本")
                Spacer()
                Text("斑马 \(UpdateChecker.currentVersion)")
                    .foregroundStyle(.secondary)
            }
            Button {
                checkForUpdate()
            } label: {
                HStack {
                    Text(checkingUpdate ? "正在检查…" : "检查更新")
                    Spacer()
                    if checkingUpdate { ProgressView() }
                }
            }
            .disabled(checkingUpdate)
        } header: {
            Text("关于")
        } footer: {
            Text("给哈哈的学习小帮手")
        }
    }

    var body: some View {
        NavigationStack {
            List {
                starsSection
                baiduSection
                resetSection
                updateNotesSection
                aboutSection
            }
            .scrollContentBackground(.hidden)
            .background(BanmaBackground())
            .navigationTitle("我的")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        if settings.parentalLockEnabled { lockPurpose = .settings }
                        else { showSettings = true }
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .onAppear {
                rootPath = settings.baiduRoot
                BaiduAPI.refreshLogin { name in settings.baiduUsername = name }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .sheet(item: $lockPurpose) { purpose in
                ParentLockView(onUnlock: {
                    lockPurpose = nil
                    if purpose == .settings { showSettings = true }
                    else { showResetAlert = true }
                }, onCancel: {
                    lockPurpose = nil
                })
            }
            .alert("确定要清除全部学习记录吗？", isPresented: $showResetAlert) {
                Button("再想想", role: .cancel) {}
                Button("继续清除", role: .destructive) { showResetAlert2 = true }
            }
            .alert("真的要清除吗？", isPresented: $showResetAlert2) {
                Button("不清除", role: .cancel) {}
                Button("确定清除", role: .destructive) { progress.reset() }
            } message: {
                Text("星星和完成记录都会清零，就没办法恢复了。")
            }
            .sheet(isPresented: $showLink, onDismiss: {
                BaiduAPI.refreshLogin { name in settings.baiduUsername = name }
            }) {
                BaiduLinkView()
            }
            .alert("检查更新", isPresented: Binding(get: { updateAlert != nil }, set: { if !$0 { updateAlert = nil } })) {
                Button("好") { updateAlert = nil }
            } message: {
                if let updateAlert = updateAlert { Text(updateAlert) }
            }
            .sheet(item: $availableRelease) { release in
                UpdateAvailableView(release: release, onDownload: {
                    guard let url = release.ipaURL else {
                        availableRelease = nil
                        updateAlert = "新版本里没有安装包。"
                        return
                    }
                    UpdateChecker.downloadIPA(from: url) { result in
                        switch result {
                        case .success(let fileURL):
                            availableRelease = nil
                            shareItem = ShareItem(url: fileURL)
                        case .failure(let error):
                            availableRelease = nil
                            updateAlert = error.localizedDescription
                        }
                    }
                }, onClose: {
                    availableRelease = nil
                })
            }
            .sheet(item: $shareItem) { item in
                ShareSheet(url: item.url)
            }
        }
    }

    private func checkForUpdate() {
        checkingUpdate = true
        UpdateChecker.check { result in
            checkingUpdate = false
            switch result {
            case .success(let release):
                if let release = release {
                    availableRelease = release
                } else {
                    updateAlert = "已经是最新版本啦"
                }
            case .failure(let error):
                updateAlert = error.localizedDescription
            }
        }
    }
}

struct BaiduLinkView: View {
    @EnvironmentObject var settings: AppSettings
    @Environment(\.dismiss) var dismiss
    @State private var code = ""
    @State private var message: String?
    @State private var linking = false

    var body: some View {
        NavigationStack {
            Form {
                Section("第一步：填应用信息") {
                    TextField("AppKey", text: $settings.baiduAppKey)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    SecureField("SecretKey", text: $settings.baiduSecretKey)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Text("去百度网盘开放平台 pan.baidu.com/union 建一个应用（免费），应用类别选“软件”，把 AppKey 和 SecretKey 填进来。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section("第二步：去百度授权") {
                    Button("打开百度授权页") {
                        if let url = BaiduAPI.authorizeURL(appKey: settings.baiduAppKey) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .disabled(settings.baiduAppKey.isEmpty)
                    Text("在打开的页面上登录百度账号，点“允许授权”，把页面显示的授权码复制回来。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section("第三步：粘贴授权码") {
                    TextField("授权码", text: $code)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Button(linking ? "正在关联…" : "完成关联") {
                        linking = true
                        message = nil
                        BaiduAPI.exchangeCode(code.trimmingCharacters(in: .whitespacesAndNewlines)) { success in
                            linking = false
                            if success {
                                BaiduAPI.refreshLogin { name in
                                    settings.baiduUsername = name
                                    dismiss()
                                }
                            } else {
                                message = "关联失败，授权码可能过期了（10 分钟有效），重新拿一个再试。"
                            }
                        }
                    }
                    .disabled(code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || linking)
                    if let message = message {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("关联百度网盘")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }
}
