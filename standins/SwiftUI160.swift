// What Encore Lite uses of SwiftUI 16.1 and iOS 16.0 lacks. Built with SwiftUI's name, so the names are the framework's.
import SwiftUI

extension View {
    /// iOS 16.0 cannot change a font's design afterwards: give text without a font of its own the design, and leave the rest.
    public func fontDesign(_ design: Font.Design?) -> some View {
        transformEnvironment(\.font) { font in if font == nil, let design { font = .system(.body, design: design) } }
    }
}
extension Text {
    // The framework has it in the type itself, not in an extension.
    @_silgen_name("$s7SwiftUI4TextV10fontDesignyAcA4FontV0E0OSgF")
    public func fontDesign(_ design: Font.Design?) -> Text { self }
}

public struct _PlatformViewRepresentableLayoutOptions: OptionSet {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
}
