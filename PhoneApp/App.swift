import SwiftUI

@main
struct NextWatchLinkHostApp: App {
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 14) {
                Image(systemName: "applewatch.radiowaves.left.and.right").font(.system(size: 54)).foregroundStyle(.tint)
                Text("NextWatch Link").font(.title.bold())
                Text("This iPhone only carries the watch app. If it isn't on your watch yet, open the Watch app, scroll to NextWatch Link and tap Install.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
            }
            .padding(28)
        }
    }
}
