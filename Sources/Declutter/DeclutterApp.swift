import SwiftUI

@main
struct DeclutterApp: App {
    @State private var model = AppModel()

    init() {
        // Running from `swift run` starts as a background process;
        // promote to a regular app so the window appears and takes focus.
        DispatchQueue.main.async {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    var body: some Scene {
        WindowGroup("Declutter") {
            ContentView()
                .environment(model)
        }
        .defaultSize(width: 1020, height: 680)
    }
}
