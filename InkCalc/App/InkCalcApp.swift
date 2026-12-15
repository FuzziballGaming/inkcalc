import SwiftUI

@main
struct InkCalcApp: App {
    @StateObject private var environment = AppEnvironment.makeLive()

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environmentObject(environment)
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                    environment.handleMemoryWarning()
                }
        }
    }
}
