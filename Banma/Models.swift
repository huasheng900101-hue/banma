import Foundation
import SwiftUI

// MARK: - 学科

enum Subject: String, CaseIterable, Identifiable {
    case english = "英语"
    case reading = "阅读"
    case thinking = "思维"
    case encyclopedia = "百科"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .english: return Color(red: 0.95, green: 0.60, blue: 0.10)
        case .reading: return Color(red: 0.30, green: 0.62, blue: 0.95)
        case .thinking: return Color(red: 0.45, green: 0.72, blue: 0.28)
        case .encyclopedia: return Color(red: 0.68, green: 0.42, blue: 0.86)
        }
    }

    var softColor: Color { color.opacity(0.14) }

    var symbol: String {
        switch self {
        case .english: return "abc"
        case .reading: return "book.fill"
        case .thinking: return "brain.head.profile"
        case .encyclopedia: return "globe.asia.australia.fill"
        }
    }

    var subtitle: String {
        switch self {
        case .english: return "斑马英语 S1–S4 · 960 节"
        case .reading: return "斑马语文 S1–S4 · 960 节"
        case .thinking: return "斑马思维 S1–S4 · 960 节"
        case .encyclopedia: return "25 个主题 · 约 300 集"
        }
    }
}

// MARK: - 一节课（主课：英语 / 阅读 / 思维）

struct Lesson: Identifiable, Hashable {
    let subject: Subject
    let level: Int      // 1...4，对应 S1–S4
    let week: Int       // 1...48
    let number: Int     // 1...5，周内第几节

    var id: String { "\(subject.rawValue)-S\(level)-w\(week)-l\(number)" }

    var title: String { "第\(number)节" }
    var weekTitle: String { "第\(week)周" }
    var levelTitle: String { "S\(level)" }
    var fileName: String { "\(number).mp4" }
    var displayName: String { "\(subject.rawValue) S\(level) 第\(week)周 第\(number)节" }
}

// MARK: - 百科一集

struct Episode: Identifiable, Hashable {
    let topic: String
    let index: Int      // 1...，主题内第几集
    let title: String

    var id: String { "baike-\(topic)-\(index)" }
    var displayName: String { "\(topic) · \(title)" }
}

// MARK: - 熊猫博士一集

struct PandaEpisode: Identifiable, Hashable {
    let topic: String   // 主题文件夹名，如 "01.食物的诞生：走进食材的世界"；"" 表示根目录的介绍视频
    let index: Int      // 主题内第几集（按文件编号；25 号只有一个无编号文件，用 0）
    let title: String
    let fileName: String?   // 已知确切文件名时填（介绍视频、无编号文件）；否则按编号找

    var id: String { "panda-\(topic)-\(index)" }
    var displayName: String {
        if topic.isEmpty { return title }
        return "\(Catalog.pandaShortName(topic)) · \(title)"
    }
}

// MARK: - 儿歌一首

struct Rhyme: Identifiable, Hashable {
    let index: Int
    let title: String

    var id: String { "rhyme-\(index)" }
}

// MARK: - 学习进度（存在手机本地）

final class ProgressStore: ObservableObject {
    @Published private(set) var completed: Set<String> = []
    @Published private(set) var stars: Int = 0

    /// 每个视频看到哪了（秒），key 是课/集的 id；中途退出下次接着看。
    @Published private(set) var positions: [String: Double] = [:]

    /// 每节课是什么时候学完的（key 是课/集的 id），用来算每周学习报告。
    private(set) var completedDates: [String: Date] = [:]

    private let completedKey = "banma.completed.v1"
    private let starsKey = "banma.stars.v1"
    private let positionsKey = "banma.positions.v1"
    private let completedDatesKey = "banma.completedDates.v1"
    private let clearedAtKey = "banma.clearedAt.v1"

    /// 上一次“清除学习记录”的时间（秒）；同步合并时用它判断哪边清过。
    var clearedAt: Double? {
        UserDefaults.standard.object(forKey: clearedAtKey) as? Double
    }

    /// 每科手动设的起点（课/集的 id）。设了以后，今日任务就从这节开始往后推。
    /// key 是板块名：英语 / 阅读 / 思维 / 百科 / 熊猫博士。
    @Published private(set) var startPoints: [String: String] = [:]
    /// 起点的显示文字（如“英语 S2 第5周第3节”），设起点时一起存。
    @Published private(set) var startLabels: [String: String] = [:]
    private let startPointsKey = "banma.startPoints.v1"
    private let startLabelsKey = "banma.startLabels.v1"

    init() {
        completed = Set(UserDefaults.standard.stringArray(forKey: completedKey) ?? [])
        stars = UserDefaults.standard.integer(forKey: starsKey)
        let raw = UserDefaults.standard.dictionary(forKey: positionsKey) ?? [:]
        var loaded: [String: Double] = [:]
        for (key, value) in raw {
            if let number = value as? NSNumber { loaded[key] = number.doubleValue }
        }
        positions = loaded
        let rawDates = UserDefaults.standard.dictionary(forKey: completedDatesKey) ?? [:]
        var loadedDates: [String: Date] = [:]
        for (key, value) in rawDates {
            if let number = value as? NSNumber { loadedDates[key] = Date(timeIntervalSince1970: number.doubleValue) }
        }
        completedDates = loadedDates
        startPoints = UserDefaults.standard.dictionary(forKey: startPointsKey) as? [String: String] ?? [:]
        startLabels = UserDefaults.standard.dictionary(forKey: startLabelsKey) as? [String: String] ?? [:]
    }

    /// 手动设一科的起点（之后每天就从这节往后上）。传 nil 表示清除，回到从头开始。
    func setStartPoint(subjectKey: String, id: String?, label: String?) {
        if let id = id, let label = label {
            startPoints[subjectKey] = id
            startLabels[subjectKey] = label
        } else {
            startPoints.removeValue(forKey: subjectKey)
            startLabels.removeValue(forKey: subjectKey)
        }
        save()
    }

    func clearStartPoint(subjectKey: String) {
        setStartPoint(subjectKey: subjectKey, id: nil, label: nil)
    }

    /// 一科的起点显示文字；没设过就显示“从头开始”。
    func startLabel(for subjectKey: String) -> String {
        startLabels[subjectKey] ?? "从头开始"
    }

    func isComplete(_ id: String) -> Bool { completed.contains(id) }

    func complete(_ id: String) {
        guard !completed.contains(id) else { return }
        completed.insert(id)
        stars += 1
        completedDates[id] = Date()
        positions.removeValue(forKey: id)
        save()
    }

    /// 本周学了几节（从周一开始算；一节课一颗星，所以星星数也一样）。
    func completedThisWeekCount() -> Int {
        let calendar = Calendar.current
        let components = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: Date())
        guard let weekStart = calendar.date(from: components) else { return 0 }
        return completedDates.values.filter { $0 >= weekStart }.count
    }

    /// 下次打开接着看的位置（秒）。不到 5 秒当从头看；播完了的位置会被清掉。
    func position(for id: String) -> Double? {
        guard let seconds = positions[id], seconds >= 5 else { return nil }
        return seconds
    }

    func savePosition(_ id: String, _ seconds: Double) {
        guard seconds >= 5, seconds.isFinite else { return }
        positions[id] = seconds
        save()
    }

    /// 视频播完了（或清记录时）把位置清掉，下次从头看。
    func clearPosition(_ id: String) {
        positions.removeValue(forKey: id)
        save()
    }

    func completedCount(for subject: Subject) -> Int {
        completed.filter { $0.hasPrefix(subject.rawValue + "-") }.count
    }

    func reset() {
        completed.removeAll()
        stars = 0
        positions.removeAll()
        completedDates.removeAll()
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: clearedAtKey)
        save()
    }

    /// 给同步用：把全部学习记录打包。
    func snapshotData() -> (completed: Set<String>, dates: [String: Date], positions: [String: Double], startPoints: [String: String], startLabels: [String: String], clearedAt: Double?) {
        (completed, completedDates, positions, startPoints, startLabels, clearedAt)
    }

    /// 给同步用：把合并后的记录整个写回来（星星按学完的课重新算）。
    func applySnapshot(completed: Set<String>, dates: [String: Date], positions: [String: Double], startPoints: [String: String], startLabels: [String: String]) {
        self.completed = completed
        self.completedDates = dates
        self.positions = positions
        self.startPoints = startPoints
        self.startLabels = startLabels
        stars = completed.count
        save()
    }

    private func save() {
        UserDefaults.standard.set(Array(completed), forKey: completedKey)
        UserDefaults.standard.set(stars, forKey: starsKey)
        UserDefaults.standard.set(startPoints, forKey: startPointsKey)
        UserDefaults.standard.set(startLabels, forKey: startLabelsKey)
        UserDefaults.standard.set(positions, forKey: positionsKey)
        var dates: [String: Double] = [:]
        for (key, date) in completedDates { dates[key] = date.timeIntervalSince1970 }
        UserDefaults.standard.set(dates, forKey: completedDatesKey)
    }
}

extension ProgressStore {
    /// 每科下一节没学完的课（按 S1→S4、周、节的顺序找）
    func nextLesson(for subject: Subject) -> Lesson? {
        nextLessons(for: subject, count: 1).first
    }

    /// 每科接下来没学完的课（按 S1→S4、周、节的顺序找，最多 count 节）。
    /// 如果这科手动设了起点，就从起点那节开始找；否则从 S1 第1周第1节开始。
    func nextLessons(for subject: Subject, count: Int) -> [Lesson] {
        let startOrdinal = startOrdinal(for: subject)
        var result: [Lesson] = []
        var ordinal = startOrdinal
        while ordinal < 960 && result.count < count {
            let level = ordinal / 240 + 1
            let week = (ordinal % 240) / 5 + 1
            let number = ordinal % 5 + 1
            let lesson = Lesson(subject: subject, level: level, week: week, number: number)
            if !completed.contains(lesson.id) { result.append(lesson) }
            ordinal += 1
        }
        return result
    }

    /// 这科手动设的起点在全科顺序里的位置（0 = S1 第1周第1节）。没设过返回 0。
    private func startOrdinal(for subject: Subject) -> Int {
        guard let startId = startPoints[subject.rawValue] else { return 0 }
        let parts = startId.split(separator: "-")
        guard parts.count == 4,
              parts[0] == subject.rawValue,
              let level = Int(parts[1].dropFirst()),
              let week = Int(parts[2].dropFirst()),
              let number = Int(parts[3].dropFirst()),
              (1...4).contains(level), (1...48).contains(week), (1...5).contains(number) else { return 0 }
        return (level - 1) * 240 + (week - 1) * 5 + (number - 1)
    }

    /// 某一级里某一周完成情况
    func completedInWeek(subject: Subject, level: Int, week: Int) -> Int {
        (1...5).filter { number in
            completed.contains(Lesson(subject: subject, level: level, week: week, number: number).id)
        }.count
    }
}

// MARK: - App 设置（网盘根路径可改）

final class AppSettings: ObservableObject {
    @Published var baiduRoot: String {
        didSet { UserDefaults.standard.set(baiduRoot, forKey: "banma.baiduRoot") }
    }

    @Published var baiduUsername: String? {
        didSet {
            if let name = baiduUsername {
                UserDefaults.standard.set(name, forKey: "banma.baiduUsername")
            } else {
                UserDefaults.standard.removeObject(forKey: "banma.baiduUsername")
            }
        }
    }

    /// 开放平台应用的 AppKey（关联百度网盘用）。
    @Published var baiduAppKey: String {
        didSet { UserDefaults.standard.set(baiduAppKey, forKey: "banma.baiduAppKey") }
    }

    /// 开放平台应用的 SecretKey（关联百度网盘用）。
    @Published var baiduSecretKey: String {
        didSet { UserDefaults.standard.set(baiduSecretKey, forKey: "banma.baiduSecret") }
    }

    /// 外观：0 跟随系统，1 浅色，2 深色。
    @Published var appearance: Int {
        didSet { UserDefaults.standard.set(appearance, forKey: "banma.appearance") }
    }

    /// 每天英语几节（0–3；0 = 今天不上这科）。
    @Published var lessonsEnglish: Int {
        didSet { UserDefaults.standard.set(lessonsEnglish, forKey: "banma.lessonsEnglish") }
    }

    /// 每天阅读几节（0–3）。
    @Published var lessonsReading: Int {
        didSet { UserDefaults.standard.set(lessonsReading, forKey: "banma.lessonsReading") }
    }

    /// 每天思维几节（0–3）。
    @Published var lessonsThinking: Int {
        didSet { UserDefaults.standard.set(lessonsThinking, forKey: "banma.lessonsThinking") }
    }

    /// 每天百科几集（0–3）。
    @Published var lessonsEncyclopedia: Int {
        didSet { UserDefaults.standard.set(lessonsEncyclopedia, forKey: "banma.lessonsEncyclopedia") }
    }

    /// 每天熊猫博士几集（0–3）。
    @Published var lessonsPanda: Int {
        didSet { UserDefaults.standard.set(lessonsPanda, forKey: "banma.lessonsPanda") }
    }

    /// 播放速度（0.75 / 1 / 1.25 / 1.5）。
    @Published var playbackSpeed: Double {
        didSet { UserDefaults.standard.set(playbackSpeed, forKey: "banma.playbackSpeed") }
    }

    /// 播放音量（0–2，1 = 100%；默认 1.5，因为之前声音太小）。
    @Published var playbackVolume: Double {
        didSet { UserDefaults.standard.set(playbackVolume, forKey: "banma.playbackVolume") }
    }

    /// 切到别的 app 时暂停视频（默认开）。
    @Published var pauseOnBackground: Bool {
        didSet { UserDefaults.standard.set(pauseOnBackground, forKey: "banma.pauseOnBackground") }
    }

    /// 播放时控制栏不用了自动收起来（默认开）。
    @Published var autoHideControls: Bool {
        didSet { UserDefaults.standard.set(autoHideControls, forKey: "banma.autoHideControls") }
    }

    /// 每天学习提醒。
    @Published var reminderEnabled: Bool {
        didSet { UserDefaults.standard.set(reminderEnabled, forKey: "banma.reminderEnabled") }
    }
    @Published var reminderHour: Int {
        didSet { UserDefaults.standard.set(reminderHour, forKey: "banma.reminderHour") }
    }
    @Published var reminderMinute: Int {
        didSet { UserDefaults.standard.set(reminderMinute, forKey: "banma.reminderMinute") }
    }

    /// 家长锁：进设置和清除学习记录要先答一道算术题。
    @Published var parentalLockEnabled: Bool {
        didSet { UserDefaults.standard.set(parentalLockEnabled, forKey: "banma.parentalLockEnabled") }
    }

    /// 多设备同步总开关（默认关；只存在本机，不会同步到另一台）。
    @Published var syncEnabled: Bool {
        didSet { UserDefaults.standard.set(syncEnabled, forKey: "banma.syncEnabled") }
    }

    init() {
        baiduRoot = UserDefaults.standard.string(forKey: "banma.baiduRoot") ?? "/斑马全套"
        baiduUsername = UserDefaults.standard.string(forKey: "banma.baiduUsername")
        baiduAppKey = UserDefaults.standard.string(forKey: "banma.baiduAppKey") ?? ""
        baiduSecretKey = UserDefaults.standard.string(forKey: "banma.baiduSecret") ?? ""
        appearance = UserDefaults.standard.integer(forKey: "banma.appearance")
        let oldLessons = UserDefaults.standard.integer(forKey: "banma.lessonsPerDay")
        let englishLessons = AppSettings.initialLessons(countKey: "banma.lessonsEnglish", toggleKey: "banma.todayEnglish", oldLessons: oldLessons)
        let readingLessons = AppSettings.initialLessons(countKey: "banma.lessonsReading", toggleKey: "banma.todayReading", oldLessons: oldLessons)
        let thinkingLessons = AppSettings.initialLessons(countKey: "banma.lessonsThinking", toggleKey: "banma.todayThinking", oldLessons: oldLessons)
        let encyclopediaLessons = AppSettings.initialLessons(countKey: "banma.lessonsEncyclopedia", toggleKey: "banma.todayEncyclopedia", oldLessons: oldLessons)
        let pandaLessons = AppSettings.initialLessons(countKey: "banma.lessonsPanda", toggleKey: "banma.todayPanda", oldLessons: oldLessons)
        lessonsEnglish = englishLessons
        lessonsReading = readingLessons
        lessonsThinking = thinkingLessons
        lessonsEncyclopedia = encyclopediaLessons
        lessonsPanda = pandaLessons
        let savedSpeed = UserDefaults.standard.double(forKey: "banma.playbackSpeed")
        playbackSpeed = [0.75, 1.0, 1.25, 1.5].contains(savedSpeed) ? savedSpeed : 1.0
        let savedVolume = UserDefaults.standard.object(forKey: "banma.playbackVolume") as? Double
        playbackVolume = (savedVolume != nil && (0...2).contains(savedVolume!)) ? savedVolume! : 1.5
        let savedPause = UserDefaults.standard.object(forKey: "banma.pauseOnBackground") as? Bool
        pauseOnBackground = savedPause ?? true
        let savedAutoHide = UserDefaults.standard.object(forKey: "banma.autoHideControls") as? Bool
        autoHideControls = savedAutoHide ?? true
        reminderEnabled = UserDefaults.standard.bool(forKey: "banma.reminderEnabled")
        let savedHour = UserDefaults.standard.integer(forKey: "banma.reminderHour")
        reminderHour = (0...23).contains(savedHour) ? savedHour : 16
        let savedMinute = UserDefaults.standard.integer(forKey: "banma.reminderMinute")
        reminderMinute = (0...59).contains(savedMinute) ? savedMinute : 0
        parentalLockEnabled = UserDefaults.standard.bool(forKey: "banma.parentalLockEnabled")
        syncEnabled = UserDefaults.standard.bool(forKey: "banma.syncEnabled")
    }

    /// 读一科每天几节：新值优先；没有新值时，旧开关关了就是 0，否则沿用旧的每天每科几节；都没有就默认 1。
    private static func initialLessons(countKey: String, toggleKey: String, oldLessons: Int) -> Int {
        if let saved = UserDefaults.standard.object(forKey: countKey) as? Int, (0...3).contains(saved) { return saved }
        if let toggle = UserDefaults.standard.object(forKey: toggleKey) as? Bool, !toggle { return 0 }
        if (1...3).contains(oldLessons) { return oldLessons }
        return 1
    }

    /// 给同步用：把合并后的设置整个写回来（百度相关的 key 和登录不同步）。
    func applySyncSettings(_ snapshot: SyncSettingsSnapshot) {
        appearance = (0...2).contains(snapshot.appearance) ? snapshot.appearance : 0
        lessonsEnglish = (0...3).contains(snapshot.lessonsEnglish) ? snapshot.lessonsEnglish : 1
        lessonsReading = (0...3).contains(snapshot.lessonsReading) ? snapshot.lessonsReading : 1
        lessonsThinking = (0...3).contains(snapshot.lessonsThinking) ? snapshot.lessonsThinking : 1
        lessonsEncyclopedia = (0...3).contains(snapshot.lessonsEncyclopedia) ? snapshot.lessonsEncyclopedia : 1
        lessonsPanda = (0...3).contains(snapshot.lessonsPanda) ? snapshot.lessonsPanda : 1
        playbackSpeed = [0.75, 1.0, 1.25, 1.5].contains(snapshot.playbackSpeed) ? snapshot.playbackSpeed : 1.0
        playbackVolume = (0...2).contains(snapshot.playbackVolume) ? snapshot.playbackVolume : 1.5
        pauseOnBackground = snapshot.pauseOnBackground
        autoHideControls = snapshot.autoHideControls
        reminderEnabled = snapshot.reminderEnabled
        reminderHour = (0...23).contains(snapshot.reminderHour) ? snapshot.reminderHour : 16
        reminderMinute = (0...59).contains(snapshot.reminderMinute) ? snapshot.reminderMinute : 0
        parentalLockEnabled = snapshot.parentalLockEnabled
        ReminderManager.apply(enabled: reminderEnabled, hour: reminderHour, minute: reminderMinute)
    }
}
