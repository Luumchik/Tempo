import SwiftUI

/// Точка входа. С флагом --fan-daemon тот же исполняемый файл работает как помощник для вентиляторов (без окон).
@main
enum Launcher {
    static func main() {
        let a = CommandLine.arguments
        if a.count >= 5, a[1] == "--fan-daemon" { FanDaemon.run(a) }
        TempoApp.main()
    }
}

struct TempoApp: App {
    @StateObject private var tracker = Tracker()
    @AppStorage("theme") private var theme = "system"
    private var scheme: ColorScheme? { theme == "light" ? .light : theme == "dark" ? .dark : nil }

    var body: some Scene {
        Window("Tempo", id: "main") {
            RootView().environmentObject(tracker).frame(minWidth: 900, minHeight: 640).preferredColorScheme(scheme)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1080, height: 760)

        MenuBarExtra {
            MiniView().environmentObject(tracker).preferredColorScheme(scheme).id(Lang.current)
        } label: {
            Label(tracker.menuTitle, systemImage: tracker.blockingActive ? "lock.fill" : "timer")
        }
        .menuBarExtraStyle(.window)
    }
}
