import SwiftUI

@main
struct QwaveApp: App {
    @AppStorage("QwaveInterfaceLanguage") private var interfaceLanguage = QwaveLanguage.initial.rawValue
    private let options: LaunchOptions
    @State private var services: AppServices

    init() {
        let options = LaunchOptions()
        self.options = options
        _services = State(initialValue: AppServices.make(for: options))
    }

    var body: some Scene {
        WindowGroup {
            RootView(initialScreen: options.screen)
                .id(interfaceLanguage)
                .environment(\.locale, QwaveLanguage.current.locale)
                .environment(services)
                .preferredColorScheme(services.settings.appearance.colorScheme)
        }
    }
}
