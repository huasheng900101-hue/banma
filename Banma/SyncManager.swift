import Foundation
import Combine

// MARK: - 多设备同步（v1.5）：学习记录通过 Dream 自己的 Oracle 服务器同步
//
// 为什么不用 iCloud：CloudKit 需要付费开发者账号才能开 iCloud 权限，
// 现在这种没签名的包也带不上。所以同步走他自己的服务器。
//
// 服务器约定（很小，之后在服务器上搭）：
//   GET  {serverURL}/sync/{code}       -> 200 返回快照 JSON；404 表示这台服务器上还没有
//   PUT  {serverURL}/sync/{code}       -> 上传快照 JSON，200
// 同步码就是唯一的钥匙：两台设备填同一个码才认作一家人。
// 同步内容只有学习记录（学完的课、星星、看到哪、每科起点、设置），
// 不含百度 AppKey/Secret 和登录 token——百度登录每台设备自己登。

/// 快照里的一组设置（只同步这些；百度相关的 key 和登录信息不同步）。
struct SyncSettingsSnapshot: Codable {
    var appearance: Int
    var lessonsEnglish: Int
    var lessonsReading: Int
    var lessonsThinking: Int
    var lessonsEncyclopedia: Int
    var lessonsPanda: Int
    var playbackSpeed: Double
    var playbackVolume: Double
    var pauseOnBackground: Bool
    var autoHideControls: Bool
    var reminderEnabled: Bool
    var reminderHour: Int
    var reminderMinute: Int
    var parentalLockEnabled: Bool
}

/// 一份完整的学习记录快照。时间都用秒（Date.timeIntervalSince1970），不依赖时区。
struct SyncSnapshot: Codable {
    var version: Int
    var deviceId: String
    /// 这份快照最后一次被改动的时间（秒）。
    var updatedAt: Double
    /// 上一次“清除学习记录”的时间（秒），没有清过就是 nil。
    /// 合并时以它为准，防止清掉的记录又被另一台设备带回来。
    var clearedAt: Double?
    var completed: [String]
    /// 每节课学完的时间（秒），key 是课/集的 id。
    var completedDates: [String: Double]
    /// 每个视频看到哪了（秒），key 是课/集的 id。
    var positions: [String: Double]
    var startPoints: [String: String]
    var startLabels: [String: String]
    var settings: SyncSettingsSnapshot

    /// 两份快照合并。学完的课取并集；位置和起点取较新那份；
    /// 设置整块取较新那份；清除时间较新的一方说了算。
    static func merge(local: SyncSnapshot, remote: SyncSnapshot) -> SyncSnapshot {
        let localCleared = local.clearedAt ?? 0
        let remoteCleared = remote.clearedAt ?? 0
        let clearedAt = max(localCleared, remoteCleared)
        var completed: Set<String>
        var dates: [String: Double]
        var positions: [String: Double]
        if localCleared > remoteCleared {
            completed = Set(local.completed)
            dates = local.completedDates
            positions = local.positions
        } else if remoteCleared > localCleared {
            completed = Set(remote.completed)
            dates = remote.completedDates
            positions = remote.positions
        } else {
            completed = Set(local.completed).union(remote.completed)
            dates = local.completedDates
            for (key, value) in remote.completedDates {
                if let old = dates[key] {
                    dates[key] = min(old, value)
                } else {
                    dates[key] = value
                }
            }
            if local.updatedAt >= remote.updatedAt {
                positions = local.positions
                for (key, value) in remote.positions where positions[key] == nil {
                    positions[key] = value
                }
            } else {
                positions = remote.positions
                for (key, value) in local.positions where positions[key] == nil {
                    positions[key] = value
                }
            }
        }
        var startPoints: [String: String]
        var startLabels: [String: String]
        if local.updatedAt >= remote.updatedAt {
            startPoints = local.startPoints
            startLabels = local.startLabels
            for (key, value) in remote.startPoints where startPoints[key] == nil {
                startPoints[key] = value
            }
            for (key, value) in remote.startLabels where startLabels[key] == nil {
                startLabels[key] = value
            }
        } else {
            startPoints = remote.startPoints
            startLabels = remote.startLabels
            for (key, value) in local.startPoints where startPoints[key] == nil {
                startPoints[key] = value
            }
            for (key, value) in local.startLabels where startLabels[key] == nil {
                startLabels[key] = value
            }
        }
        let settings = local.updatedAt >= remote.updatedAt ? local.settings : remote.settings
        // 保持一致：学完的课不需要断点位置，没学完的课不该有完成时间。
        for id in completed {
            positions.removeValue(forKey: id)
        }
        for key in dates.keys where !completed.contains(key) {
            dates.removeValue(forKey: key)
        }
        let mergedCleared: Double? = clearedAt == 0 ? nil : clearedAt
        return SyncSnapshot(
            version: 1,
            deviceId: local.deviceId,
            updatedAt: max(local.updatedAt, remote.updatedAt),
            clearedAt: mergedCleared,
            completed: Array(completed).sorted(),
            completedDates: dates,
            positions: positions,
            startPoints: startPoints,
            startLabels: startLabels,
            settings: settings
        )
    }
}

final class SyncManager: ObservableObject {
    static let shared = SyncManager()

    /// 同步状态，给设置页显示。
    @Published private(set) var statusMessage: String = "还没同步过"
    /// 服务器上有没有百度登录（传过一次登录就有），给百度走服务器用。
    @Published var serverBaiduConfigured = false
    @Published private(set) var lastSync: Date?
    @Published private(set) var isSyncing = false

    /// 服务器地址，如 https://sync.example.com。空着表示不同步。
    @Published var serverURL: String {
        didSet { UserDefaults.standard.set(serverURL, forKey: "banma.syncServerURL") }
    }
    /// 同步码：两台设备填同一个码才同步。8 位，分两组显示。
    @Published var syncCode: String {
        didSet { UserDefaults.standard.set(syncCode, forKey: "banma.syncCode") }
    }

    /// 服务器地址和同步码都填了（不同步开关的事；百度走服务器也只看这个）。
    var serverAddressConfigured: Bool {
        !serverURL.trimmingCharacters(in: .whitespaces).isEmpty
            && !syncCode.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var isConfigured: Bool {
        (settings?.syncEnabled ?? false) && serverAddressConfigured
    }

    private let deviceId: String
    private weak var progress: ProgressStore?
    private weak var settings: AppSettings?
    private var cancellables = Set<AnyCancellable>()
    private var attached = false
    private var uploadWorkItem: DispatchWorkItem?
    /// 正在把远端合进本地时为 true，这期间本地变化不触发上传，避免来回倒。
    private var isApplying = false
    private var syncAgain = false

    private init() {
        serverURL = UserDefaults.standard.string(forKey: "banma.syncServerURL") ?? ""
        syncCode = UserDefaults.standard.string(forKey: "banma.syncCode") ?? ""
        if let saved = UserDefaults.standard.string(forKey: "banma.deviceId") {
            deviceId = saved
        } else {
            let fresh = UUID().uuidString
            UserDefaults.standard.set(fresh, forKey: "banma.deviceId")
            deviceId = fresh
        }
    }

    /// App 启动时接上进度和设置，之后本地一改就排队上传，启动时拉一次远端。
    func attach(progress: ProgressStore, settings: AppSettings) {
        guard !attached else { return }
        attached = true
        self.progress = progress
        self.settings = settings
        progress.objectWillChange
            .sink { [weak self] in self?.scheduleUpload() }
            .store(in: &cancellables)
        settings.objectWillChange
            .sink { [weak self] in self?.scheduleUpload() }
            .store(in: &cancellables)
        syncNowIfConfigured()
        refreshServerBaiduStatus()
    }

    /// 问一下服务器上有没有百度登录（传过一次登录就有）。
    func refreshServerBaiduStatus() {
        guard let base = normalizedServerURL(), let code = normalizedCode() else {
            serverBaiduConfigured = false
            return
        }
        var request = URLRequest(url: base.appendingPathComponent("baidu").appendingPathComponent("status"))
        request.httpMethod = "GET"
        request.setValue(code, forHTTPHeaderField: "X-Sync-Code")
        request.timeoutInterval = 10
        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            guard let self = self, let data = data,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            DispatchQueue.main.async {
                self.serverBaiduConfigured = (obj["configured"] as? Bool) ?? false
            }
        }.resume()
    }

    /// 生成一个新的同步码（8 位，去掉了容易认错的 0/O/1/I/L）。
    /// 换码后旧码的数据还留在服务器上，填回旧码就能找回来；两台设备要一起换。
    func regenerateCode() {
        let alphabet = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
        var code = ""
        for _ in 0..<8 {
            let index = Int.random(in: 0..<alphabet.count)
            code.append(alphabet[index])
        }
        let head = code.prefix(4)
        let tail = code.dropFirst(4)
        syncCode = "\(head)-\(tail)"
    }

    /// 本地改了，等 2 秒没再改就同步一次（学完一课、调设置都会走这里）。
    func scheduleUpload() {
        guard !isApplying, isConfigured else { return }
        uploadWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.syncNow() }
        uploadWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: item)
    }

    func syncNowIfConfigured() {
        guard isConfigured else { return }
        syncNow()
    }

    /// 同步一次：先拉远端，合并，再把合并后的结果推上去。
    func syncNow() {
        guard isConfigured else { return }
        guard !isSyncing else {
            syncAgain = true
            return
        }
        guard let progress = progress, let settings = settings else { return }
        guard let base = normalizedServerURL(), let code = normalizedCode() else {
            setStatus("服务器地址不对，检查一下")
            return
        }
        guard isValidCode else {
            setStatus("同步码不对：要 8 位字母或数字，不能有 0 和 1，点“换一个”生成一个")
            return
        }
        isSyncing = true
        setStatus("正在同步…")
        let local = snapshot(progress: progress, settings: settings)
        let url = base.appendingPathComponent("sync").appendingPathComponent(code)
        var getRequest = URLRequest(url: url)
        getRequest.httpMethod = "GET"
        getRequest.timeoutInterval = 15
        let session = URLSession(configuration: .default)
        session.dataTask(with: getRequest) { [weak self] data, response, error in
            guard let self = self else { return }
            if let error = error {
                self.finishSyncFailed("同步失败：\(error.localizedDescription)")
                return
            }
            let http = response as? HTTPURLResponse
            if http?.statusCode == 404 || data == nil || data?.isEmpty == true {
                // 服务器上还没有，本地这份就是第一份。
                self.putSnapshot(local, to: url, session: session)
                return
            }
            guard http?.statusCode == 200, let data = data else {
                self.finishSyncFailed("同步失败：服务器返回了 \(http?.statusCode ?? 0)")
                return
            }
            let decoder = JSONDecoder()
            guard let remote = try? decoder.decode(SyncSnapshot.self, from: data) else {
                self.finishSyncFailed("同步失败：服务器上的数据读不懂")
                return
            }
            let merged = SyncSnapshot.merge(local: local, remote: remote)
            self.applyMerged(merged, progress: progress, settings: settings)
            self.putSnapshot(merged, to: url, session: session)
        }.resume()
    }

    private func putSnapshot(_ snapshot: SyncSnapshot, to url: URL, session: URLSession) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let body = try? encoder.encode(snapshot) else {
            finishSyncFailed("同步失败：本地数据打包不出来")
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        request.timeoutInterval = 15
        session.dataTask(with: request) { [weak self] _, response, error in
            guard let self = self else { return }
            if let error = error {
                self.finishSyncFailed("同步失败：\(error.localizedDescription)")
                return
            }
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                self.finishSyncFailed("同步失败：服务器返回了 \((response as? HTTPURLResponse)?.statusCode ?? 0)")
                return
            }
            DispatchQueue.main.async {
                self.lastSync = Date()
                self.setStatus("已同步")
                self.isSyncing = false
                if self.syncAgain {
                    self.syncAgain = false
                    self.syncNow()
                }
            }
        }.resume()
    }

    private func finishSyncFailed(_ message: String) {
        DispatchQueue.main.async {
            self.setStatus(message)
            self.isSyncing = false
            if self.syncAgain {
                self.syncAgain = false
                self.syncNow()
            }
        }
    }

    private func setStatus(_ message: String) {
        DispatchQueue.main.async {
            self.statusMessage = message
        }
    }

    private func applyMerged(_ merged: SyncSnapshot, progress: ProgressStore, settings: AppSettings) {
        DispatchQueue.main.async {
            self.isApplying = true
            progress.applySnapshot(
                completed: Set(merged.completed),
                dates: merged.completedDates.mapValues { Date(timeIntervalSince1970: $0) },
                positions: merged.positions,
                startPoints: merged.startPoints,
                startLabels: merged.startLabels
            )
            settings.applySyncSettings(merged.settings)
            self.isApplying = false
        }
    }

    private func snapshot(progress: ProgressStore, settings: AppSettings) -> SyncSnapshot {
        let data = progress.snapshotData()
        var dates: [String: Double] = [:]
        for (key, date) in data.dates {
            dates[key] = date.timeIntervalSince1970
        }
        let settingsSnapshot = SyncSettingsSnapshot(
            appearance: settings.appearance,
            lessonsEnglish: settings.lessonsEnglish,
            lessonsReading: settings.lessonsReading,
            lessonsThinking: settings.lessonsThinking,
            lessonsEncyclopedia: settings.lessonsEncyclopedia,
            lessonsPanda: settings.lessonsPanda,
            playbackSpeed: settings.playbackSpeed,
            playbackVolume: settings.playbackVolume,
            pauseOnBackground: settings.pauseOnBackground,
            autoHideControls: settings.autoHideControls,
            reminderEnabled: settings.reminderEnabled,
            reminderHour: settings.reminderHour,
            reminderMinute: settings.reminderMinute,
            parentalLockEnabled: settings.parentalLockEnabled
        )
        return SyncSnapshot(
            version: 1,
            deviceId: deviceId,
            updatedAt: Date().timeIntervalSince1970,
            clearedAt: data.clearedAt,
            completed: Array(data.completed).sorted(),
            completedDates: dates,
            positions: data.positions,
            startPoints: data.startPoints,
            startLabels: data.startLabels,
            settings: settingsSnapshot
        )
    }

    /// 服务器地址去掉末尾的 /；没写 http(s):// 就补 http://（有条件尽量用 https）。
    func normalizedServerURL() -> URL? {
        var text = serverURL.trimmingCharacters(in: .whitespaces)
        while text.hasSuffix("/") {
            text.removeLast()
        }
        guard !text.isEmpty else { return nil }
        if !text.contains("://") {
            text = "http://" + text
        }
        return URL(string: text)
    }

    /// 同步码去掉 - 和空格，统一成大写。
    func normalizedCode() -> String? {
        let code = syncCode
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: " ", with: "")
            .uppercased()
        return code.isEmpty ? nil : code
    }

    /// 同步码必须是 8 位：字母 A-Z（不含 I、L、O）+ 数字 2-9（不含 0、1），
    /// 和服务器认的格式一致。填错了服务器会报 401/404，不如在本地先拦下来，直接告诉他。
    var isValidCode: Bool {
        guard let code = normalizedCode(), code.count == 8 else { return false }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHJKMNPQRSTUVWXYZ23456789")
        return code.unicodeScalars.allSatisfy { allowed.contains($0) }
    }
}
