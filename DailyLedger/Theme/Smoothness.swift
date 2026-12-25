import SwiftUI

/// Keeps one computed value until its key changes, so redrawing a screen does
/// not repeat the work behind it.
final class NLMemo<Value> {
    private var key: String?
    private var stored: Value?

    func value(for key: String, _ make: () -> Value) -> Value {
        if key == self.key, let stored { return stored }
        let made = make()
        self.key = key
        stored = made
        return made
    }
}

/// Builds a pushed page when it opens, not each time the menu behind it redraws.
struct NLLazyPage<Content: View>: View {
    private let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) { self.content = content }

    var body: some View { content() }
}

/// Remembers whether an API key is saved. Asking the Keychain takes long enough
/// to be felt when a menu asks several times while opening.
final class KeyPresence {
    private let lock = NSLock()
    private var isSaved: Bool?
    private var checkedAt = Date.distantPast

    func value(_ read: () -> Bool) -> Bool {
        lock.lock()
        let known = isSaved
        let age = Date().timeIntervalSince(checkedAt)
        lock.unlock()
        // "No key" can also mean the iPhone was still locked, so check that again.
        if let known, known || age < 5 { return known }
        let fresh = read()
        lock.lock()
        isSaved = fresh
        checkedAt = Date()
        lock.unlock()
        return fresh
    }

    func reset() {
        lock.lock()
        isSaved = nil
        lock.unlock()
    }
}
