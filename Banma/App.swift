import SwiftUI
import AVFoundation

@main
struct BanmaApp: App {
    @StateObject private var progress = ProgressStore()
    @StateObject private var settings = AppSettings()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // 视频是学习用的：就算手机开了静音键也要有声音
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
    }

    /// 外观设置对应的配色：跟随系统时为 nil。
    private var colorScheme: ColorScheme? {
        switch settings.appearance {
        case 1: return .light
        case 2: return .dark
        default: return nil
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(progress)
                .environmentObject(settings)
                .environmentObject(SyncManager.shared)
                .preferredColorScheme(colorScheme)
                .onAppear {
                    SyncManager.shared.attach(progress: progress, settings: settings)
                }
                .onChange(of: scenePhase) { _, newPhase in
                    // 切回 app 时拉一次远端，另一台上的进度就过来了。
                    if newPhase == .active {
                        SyncManager.shared.syncNowIfConfigured()
                    }
                }
        }
    }
}
