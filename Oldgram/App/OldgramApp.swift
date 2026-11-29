import SwiftUI

@main
struct OldgramApp: App {
    @State private var telegram = TelegramService()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(telegram)
                .tint(TG.accent)
        }
    }
}

struct RootView: View {
    @Environment(TelegramService.self) private var telegram

    var body: some View {
        Group {
            if telegram.step == .ready {
                MainView()
            } else {
                AuthFlowView()
            }
        }
        .animation(.default, value: telegram.step)
    }
}
