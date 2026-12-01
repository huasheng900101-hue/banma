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
        save()
    }

    private func save() {
        UserDefaults.standard.set(Array(completed), forKey: completedKey)
        UserDefaults.standard.set(stars, forKey: starsKey)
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
    func nextLessons(for subject: Subject, count: Int) -> [Lesson] {
        var result: [Lesson] = []
        for level in 1...4 {
            for week in 1...48 {
                for number in 1...5 {
                    let lesson = Lesson(subject: subject, level: level, week: week, number: number)
                    if !completed.contains(lesson.id) {
                        result.append(lesson)
                        if result.count >= count { return result }
                    }
                }
            }
        }
        return result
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

    /// 每天每科几节（1–3）。
    @Published var lessonsPerDay: Int {
        didSet { UserDefaults.standard.set(lessonsPerDay, forKey: "banma.lessonsPerDay") }
    }

    /// 播放速度（0.75 / 1 / 1.25 / 1.5）。
    @Published var playbackSpeed: Double {
        didSet { UserDefaults.standard.set(playbackSpeed, forKey: "banma.playbackSpeed") }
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

    /// 今日任务里出现哪些科（设置里自己开关）。
    @Published var todayEnglish: Bool {
        didSet { UserDefaults.standard.set(todayEnglish, forKey: "banma.todayEnglish") }
    }
    @Published var todayReading: Bool {
        didSet { UserDefaults.standard.set(todayReading, forKey: "banma.todayReading") }
    }
    @Published var todayThinking: Bool {
        didSet { UserDefaults.standard.set(todayThinking, forKey: "banma.todayThinking") }
    }
    @Published var todayEncyclopedia: Bool {
        didSet { UserDefaults.standard.set(todayEncyclopedia, forKey: "banma.todayEncyclopedia") }
    }
    @Published var todayPanda: Bool {
        didSet { UserDefaults.standard.set(todayPanda, forKey: "banma.todayPanda") }
    }

    init() {
        baiduRoot = UserDefaults.standard.string(forKey: "banma.baiduRoot") ?? "/斑马全套"
        baiduUsername = UserDefaults.standard.string(forKey: "banma.baiduUsername")
        baiduAppKey = UserDefaults.standard.string(forKey: "banma.baiduAppKey") ?? ""
        baiduSecretKey = UserDefaults.standard.string(forKey: "banma.baiduSecret") ?? ""
        appearance = UserDefaults.standard.integer(forKey: "banma.appearance")
        let savedLessons = UserDefaults.standard.integer(forKey: "banma.lessonsPerDay")
        lessonsPerDay = (1...3).contains(savedLessons) ? savedLessons : 1
        let savedSpeed = UserDefaults.standard.double(forKey: "banma.playbackSpeed")
        playbackSpeed = [0.75, 1.0, 1.25, 1.5].contains(savedSpeed) ? savedSpeed : 1.0
        reminderEnabled = UserDefaults.standard.bool(forKey: "banma.reminderEnabled")
        let savedHour = UserDefaults.standard.integer(forKey: "banma.reminderHour")
        reminderHour = (0...23).contains(savedHour) ? savedHour : 16
        let savedMinute = UserDefaults.standard.integer(forKey: "banma.reminderMinute")
        reminderMinute = (0...59).contains(savedMinute) ? savedMinute : 0
        parentalLockEnabled = UserDefaults.standard.bool(forKey: "banma.parentalLockEnabled")
        todayEnglish = UserDefaults.standard.object(forKey: "banma.todayEnglish") as? Bool ?? true
        todayReading = UserDefaults.standard.object(forKey: "banma.todayReading") as? Bool ?? true
        todayThinking = UserDefaults.standard.object(forKey: "banma.todayThinking") as? Bool ?? true
        todayEncyclopedia = UserDefaults.standard.object(forKey: "banma.todayEncyclopedia") as? Bool ?? true
        todayPanda = UserDefaults.standard.object(forKey: "banma.todayPanda") as? Bool ?? true
    }
}
