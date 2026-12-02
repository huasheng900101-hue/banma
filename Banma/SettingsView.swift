import SwiftUI
import UserNotifications

// MARK: - 设置页（我的右上角齿轮）：外观、今日课程、播放速度、学习提醒、家长锁、每周报告、百度网盘、清除学习记录、关于

struct SettingsView: View {
    @EnvironmentObject var progress: ProgressStore
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var sync: SyncManager
    @State private var showLink = false
    @State private var rootPath = ""
    @State private var serverURLText = ""
    @State private var baiduUploadMessage = ""
    @State private var showResetAlert = false
    @State private var showResetAlert2 = false
    @State private var checkingUpdate = false
    @State private var updateAlert: String?
    @State private var availableRelease: UpdateChecker.Release?
    @State private var shareItem: ShareItem?
    @State private var showUpdateNotes = false
    @State private var clearStartKey: String?
    @State private var showClearStartAlert = false

    /// 提醒时间的 Date 绑定（设置里只存时和分）。
    private var reminderTime: Binding<Date> {
        Binding(
            get: {
                var components = DateComponents()
                components.hour = settings.reminderHour
                components.minute = settings.reminderMinute
                return Calendar.current.date(from: components) ?? Date()
            },
            set: { date in
                let components = Calendar.current.dateComponents([.hour, .minute], from: date)
                settings.reminderHour = components.hour ?? 16
                settings.reminderMinute = components.minute ?? 0
                ReminderManager.apply(enabled: settings.reminderEnabled, hour: settings.reminderHour, minute: settings.reminderMinute)
            }
        )
    }

    private var appearanceSection: some View {
        Section("外观") {
            Picker("外观", selection: $settings.appearance) {
                Text("跟随系统").tag(0)
                Text("浅色").tag(1)
                Text("深色").tag(2)
            }
            .pickerStyle(.segmented)
        }
    }

    private var todayCoursesSection: some View {
        Section("今日课程") {
            TodaySubjectRow(
                name: "英语",
                count: $settings.lessonsEnglish,
                startText: "起点：\(progress.startLabel(for: "英语"))",
                hasStartPoint: progress.startPoints["英语"] != nil,
                onTapStart: { clearStartKey = "英语"; showClearStartAlert = true }
            )
            TodaySubjectRow(
                name: "阅读",
                count: $settings.lessonsReading,
                startText: "起点：\(progress.startLabel(for: "阅读"))",
                hasStartPoint: progress.startPoints["阅读"] != nil,
                onTapStart: { clearStartKey = "阅读"; showClearStartAlert = true }
            )
            TodaySubjectRow(
                name: "思维",
                count: $settings.lessonsThinking,
                startText: "起点：\(progress.startLabel(for: "思维"))",
                hasStartPoint: progress.startPoints["思维"] != nil,
                onTapStart: { clearStartKey = "思维"; showClearStartAlert = true }
            )
            TodaySubjectRow(
                name: "百科",
                count: $settings.lessonsEncyclopedia,
                startText: "起点：\(progress.startLabel(for: "百科"))",
                hasStartPoint: progress.startPoints["百科"] != nil,
                onTapStart: { clearStartKey = "百科"; showClearStartAlert = true }
            )
            TodaySubjectRow(
                name: "熊猫博士",
                count: $settings.lessonsPanda,
                startText: "起点：\(progress.startLabel(for: "熊猫博士"))",
                hasStartPoint: progress.startPoints["熊猫博士"] != nil,
                onTapStart: { clearStartKey = "熊猫博士"; showClearStartAlert = true }
            )
            Text("每个板块每天上几节，0 节就是今天不上这科。想换起点，去内容里长按一节课，选“从这节开始上”；点下面的起点可以清除它，回到从头开始。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var playbackSection: some View {
        Section("播放设置") {
            Picker("播放速度", selection: $settings.playbackSpeed) {
                Text("0.75 倍").tag(0.75)
                Text("1 倍").tag(1.0)
                Text("1.25 倍").tag(1.25)
                Text("1.5 倍").tag(1.5)
            }
            HStack {
                Text("音量")
                Slider(value: $settings.playbackVolume, in: 0...2, step: 0.05)
                Text("\(Int(settings.playbackVolume * 100))%")
                    .frame(width: 48, alignment: .trailing)
                    .foregroundStyle(.secondary)
            }
            Toggle("切到后台时暂停", isOn: $settings.pauseOnBackground)
            Toggle("控制栏自动隐藏", isOn: $settings.autoHideControls)
            Text("点一下视频弹出控制栏，点两下暂停/继续，控制栏右上角能切横屏。音量默认 150%，觉得声音小就往上调。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var reminderSection: some View {
        Section("学习提醒") {
            Toggle("每天学习提醒", isOn: $settings.reminderEnabled)
                .onChange(of: settings.reminderEnabled) { _, enabled in
                    ReminderManager.apply(enabled: enabled, hour: settings.reminderHour, minute: settings.reminderMinute)
                }
            if settings.reminderEnabled {
                DatePicker("提醒时间", selection: reminderTime, displayedComponents: .hourAndMinute)
            }
        }
    }

    private var parentLockSection: some View {
        Section("家长锁") {
            Toggle("家长锁", isOn: $settings.parentalLockEnabled)
            Text("打开后，进设置和清除学习记录要先答一道算术题，防止哈哈乱点。")
                .font(.caption)
                .foregroundStyle(.secondary)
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

    private var syncSection: some View {
        Section("多设备同步") {
            Toggle("多设备同步", isOn: $settings.syncEnabled)
                .onChange(of: settings.syncEnabled) { _, on in
                    if on { sync.syncNowIfConfigured() }
                }
            HStack {
                Text("服务器地址")
                TextField("https://…", text: $serverURLText)
                    .multilineTextAlignment(.trailing)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onChange(of: serverURLText) { _, newValue in
                        sync.serverURL = newValue
                    }
            }
            .disabled(!settings.syncEnabled)
            HStack {
                Text("同步码")
                TextField("XXXX-XXXX", text: $sync.syncCode)
                    .multilineTextAlignment(.trailing)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.characters)
                Button("换一个") { sync.regenerateCode() }
            }
            .disabled(!settings.syncEnabled)
            Button(sync.isSyncing ? "正在同步…" : "立即同步") {
                sync.syncNow()
            }
            .disabled(sync.isSyncing || !sync.isConfigured || !settings.syncEnabled)
            HStack {
                Text("状态")
                Spacer()
                Text(syncStatusText)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Text("百度走服务器")
                Spacer()
                Text(sync.serverBaiduConfigured ? "服务器上有登录" : "服务器上还没有登录")
                    .foregroundStyle(.secondary)
            }
            Button("把百度登录传到服务器") {
                baiduUploadMessage = "正在传…"
                BaiduAPI.uploadLoginToServer { _, message in
                    baiduUploadMessage = message
                }
            }
            .disabled(settings.baiduUsername == nil || !sync.serverAddressConfigured)
            if !baiduUploadMessage.isEmpty {
                Text(baiduUploadMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("两台设备填同一个同步码，学习记录（学完的课、星星、看到哪、每科起点、设置）就会通过你的服务器同步，在另一台上接着学。百度登录不同步，每台设备自己登。服务器地址要带 http:// 或 https://，有条件尽量用 https。百度也可以走服务器：把登录传上去之后，两台设备都不用再登百度了，视频还是直接从百度播，不经过服务器。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var syncStatusText: String {
        if let last = sync.lastSync {
            let formatter = DateFormatter()
            formatter.dateFormat = "M月d日 HH:mm"
            let timeText = formatter.string(from: last)
            return "\(sync.statusMessage) · 上次 \(timeText)"
        }
        return sync.statusMessage
    }

    private var resetSection: some View {
        Section {
            Button("清除学习记录", role: .destructive) {
                showResetAlert = true
            }
        }
    }

    private var aboutSection: some View {
        Section {
            Button {
                showUpdateNotes = true
            } label: {
                HStack {
                    Text("当前版本")
                        .foregroundStyle(.primary)
                    Spacer()
                    Text("斑马 \(UpdateChecker.currentVersion)")
                        .foregroundStyle(.secondary)
                }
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
                appearanceSection
                todayCoursesSection
                playbackSection
                reminderSection
                parentLockSection
                baiduSection
                syncSection
                resetSection
                aboutSection
            }
            .scrollContentBackground(.hidden)
            .background(BanmaBackground())
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                rootPath = settings.baiduRoot
                serverURLText = sync.serverURL
                sync.refreshServerBaiduStatus()
                BaiduAPI.refreshLogin { name in settings.baiduUsername = name }
            }
            .sheet(isPresented: $showLink, onDismiss: {
                BaiduAPI.refreshLogin { name in settings.baiduUsername = name }
            }) {
                BaiduLinkView()
            }
            .sheet(isPresented: $showUpdateNotes) {
                UpdateNotesView()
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
            .alert("清除起点？", isPresented: $showClearStartAlert) {
                Button("取消", role: .cancel) { clearStartKey = nil }
                Button("清除", role: .destructive) {
                    if let key = clearStartKey { progress.clearStartPoint(subjectKey: key) }
                    clearStartKey = nil
                }
            } message: {
                if let key = clearStartKey {
                    Text("“\(key)”的起点会回到从头开始，今日任务从最早没学完的那节开始。")
                }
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

// MARK: - 今日课程里一科的行：名字、起点、每天几节

struct TodaySubjectRow: View {
    let name: String
    @Binding var count: Int
    let startText: String
    let hasStartPoint: Bool
    let onTapStart: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(name)
                Spacer()
                Stepper(value: $count, in: 0...3) {
                    Text("\(count) 节")
                }
            }
            Button(action: onTapStart) {
                Text(startText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .disabled(!hasStartPoint)
        }
    }
}

// MARK: - 更新内容：点“关于”里的当前版本号打开

struct UpdateNotesView: View {
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(ReleaseNotes.currentItems, id: \.self) { item in
                    Text("· " + item)
                        .font(.subheadline)
                }
            }
            .scrollContentBackground(.hidden)
            .background(BanmaBackground())
            .navigationTitle("更新内容 · 斑马 \(ReleaseNotes.currentVersion)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("好") { dismiss() }
                }
            }
        }
    }
}

// MARK: - 家长锁：一道简单算术题，答对了才能进设置/清记录

struct ParentLockView: View {
    let onUnlock: () -> Void
    let onCancel: () -> Void
    @State private var a = Int.random(in: 2...9)
    @State private var b = Int.random(in: 2...9)
    @State private var answer = ""
    @State private var wrong = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Text("家长验证")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                Text("请算一算：\(a) + \(b) = ?")
                    .font(.title3)
                TextField("答案", text: $answer)
                    .keyboardType(.numberPad)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 120)
                    .multilineTextAlignment(.center)
                if wrong {
                    Text("不对，再算算")
                        .foregroundStyle(.red)
                        .font(.subheadline)
                }
                Button("确认") {
                    if Int(answer) == a + b { onUnlock() }
                    else { wrong = true; answer = "" }
                }
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .banmaGlass(tint: Color(red: 0.95, green: 0.60, blue: 0.10), interactive: true, cornerRadius: 14)
            }
            .padding()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { onCancel() }
                }
            }
        }
    }
}

// MARK: - 每天学习提醒：每天到点发一条本地通知

enum ReminderManager {
    static func apply(enabled: Bool, hour: Int, minute: Int) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["banma.dailyReminder"])
        guard enabled else { return }
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "该学习啦，哈哈"
            content.body = "今天的斑马课还没学完，快来看看吧"
            content.sound = .default
            var date = DateComponents()
            date.hour = hour
            date.minute = minute
            let trigger = UNCalendarNotificationTrigger(dateMatching: date, repeats: true)
            let request = UNNotificationRequest(identifier: "banma.dailyReminder", content: content, trigger: trigger)
            center.add(request)
        }
    }
}
