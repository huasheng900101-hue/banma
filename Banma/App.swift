import SwiftUI

@main
struct BanmaApp: App {
    @StateObject private var progress = ProgressStore()
    @StateObject private var settings = AppSettings()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(progress)
                .environmentObject(settings)
        }
    }
}
