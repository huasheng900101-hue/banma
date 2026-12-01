import SwiftUI
import UserNotifications

// MARK: - 设置页（我的右上角齿轮）：外观、每天几节、播放速度、学习提醒、家长锁、每周报告

struct SettingsView: View {
    @EnvironmentObject var progress: ProgressStore
    @EnvironmentObject var settings: AppSettings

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

    var body: some View {
        NavigationStack {
            List {
                Section("外观") {
                    Picker("外观", selection: $settings.appearance) {
                        Text("跟随系统").tag(0)
                        Text("浅色").tag(1)
                        Text("深色").tag(2)
                    }
                    .pickerStyle(.segmented)
                }

                Section("每天学习") {
                    Stepper("每天每科 \(settings.lessonsPerDay) 节", value: $settings.lessonsPerDay, in: 1...3)
                    Text("今日任务里每科出现几节课，英语、阅读、思维都按这个数来。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("今日课程") {
                    Toggle("英语", isOn: $settings.todayEnglish)
                    Toggle("阅读", isOn: $settings.todayReading)
                    Toggle("思维", isOn: $settings.todayThinking)
                    Toggle("百科", isOn: $settings.todayEncyclopedia)
                    Toggle("熊猫博士", isOn: $settings.todayPanda)
                    Text("今日任务里只出现打开的科，关掉的今天就不学。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("播放") {
                    Picker("播放速度", selection: $settings.playbackSpeed) {
                        Text("0.75 倍").tag(0.75)
                        Text("1 倍").tag(1.0)
                        Text("1.25 倍").tag(1.25)
                        Text("1.5 倍").tag(1.5)
                    }
                }

                Section("学习提醒") {
                    Toggle("每天学习提醒", isOn: $settings.reminderEnabled)
                        .onChange(of: settings.reminderEnabled) { _, enabled in
                            ReminderManager.apply(enabled: enabled, hour: settings.reminderHour, minute: settings.reminderMinute)
                        }
                    if settings.reminderEnabled {
                        DatePicker("提醒时间", selection: reminderTime, displayedComponents: .hourAndMinute)
                    }
                }

                Section("家长锁") {
                    Toggle("家长锁", isOn: $settings.parentalLockEnabled)
                    Text("打开后，进设置和清除学习记录要先答一道算术题，防止哈哈乱点。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("本周学习报告") {
                    let weekCount = progress.completedThisWeekCount()
                    HStack {
                        Text("本周学了")
                        Spacer()
                        Text("\(weekCount) 节")
                            .font(.headline)
                    }
                    HStack {
                        Text("得了小星星")
                        Spacer()
                        Text("⭐ \(weekCount)")
                            .font(.headline)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(BanmaBackground())
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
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
