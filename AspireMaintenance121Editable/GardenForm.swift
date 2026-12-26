import SwiftUI

// One set of form parts for both designs.
// Original: each part is the same system control as before.
// Garden Modern: soft cards, bold section titles, labelled fields and full-width rows.

extension AspireDesign {
    /// Sentence case in Garden Modern ("Company identity"), unchanged in Original ("Company Identity").
    static func title(_ text: String) -> String {
        guard isModern else { return text }
        let names: Set<String> = ["Gmail", "Apple", "Aspire", "Home"]
        let words = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        return words.enumerated().map { index, word in
            if word == "&" { return "and" }
            // A new sentence keeps its capital.
            if index > 0, let end = words[index - 1].last, "?.!".contains(end) { return word }
            guard index > 0, let first = word.first, first.isUppercase, !names.contains(word) else { return word }
            let letters = word.filter(\.isLetter)
            // Leave PDF, IBAN and API as they are.
            if letters.count > 1, letters == letters.uppercased() { return word }
            return word.lowercased()
        }.joined(separator: " ")
    }

    /// Placeholder under a field's label. Original keeps the field name as its placeholder.
    static func hint(_ text: String) -> Text? { isModern ? Text(text) : nil }
}

// MARK: - Form and section

struct AspireForm<Content: View>: View {
    private let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        if AspireDesign.isModern {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) { content }
                    .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 32)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(G.bg.ignoresSafeArea())
            .font(G.text(16))
            .tint(G.leafT)
            #if targetEnvironment(simulator)
            .modifier(GardenPreviewScroll())
            #endif
        } else {
            Form { content }
        }
    }
}

struct AspireSection<Content: View>: View {
    private let title: String?
    private let footer: String?
    private let content: Content

    init(_ title: String? = nil, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        if AspireDesign.isModern {
            VStack(alignment: .leading, spacing: 10) {
                if let title { Text(title).font(G.display(18.5)).foregroundStyle(G.ink).accessibilityAddTraits(.isHeader) }
                GardenRows { content }
                if let footer { Text(footer).font(G.text(14)).foregroundStyle(G.mut).fixedSize(horizontal: false, vertical: true) }
            }
        } else {
            switch (title, footer) {
            case (nil, nil): Section { content }
            case (let title?, nil): Section(title) { content }
            case (nil, let footer?): Section { content } footer: { Text(footer) }
            case (let title?, let footer?): Section { content } header: { Text(title) } footer: { Text(footer) }
            }
        }
    }
}

/// A short explanation between sections.
struct AspireNote: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        if AspireDesign.isModern {
            Text(text).font(G.text(14.5)).foregroundStyle(G.mut).fixedSize(horizontal: false, vertical: true)
        } else {
            Section { Text(text).font(.footnote).foregroundStyle(.secondary) }
        }
    }
}

/// Puts any rows on one soft card with a thin line between them.
struct GardenRows<Content: View>: View {
    private let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        _VariadicView.Tree(GardenRowsLayout()) { content }
            .buttonStyle(GardenRowButton())
            .labelStyle(GardenRowLabel())
            .labeledContentStyle(GardenLabeledValue())
            .disclosureGroupStyle(GardenDisclosure())
            .toggleStyle(GardenToggle())
    }
}

private struct GardenRowsLayout: _VariadicView_UnaryViewRoot {
    @ViewBuilder func body(children: _VariadicView.Children) -> some View {
        if !children.isEmpty {
            let last = children.last?.id
            VStack(spacing: 0) {
                ForEach(children) { child in
                    child
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, minHeight: 57, alignment: .leading)
                    if child.id != last { GardenLine() }
                }
            }
            .padding(.horizontal, 16)
            .background(G.surf, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }
}

// MARK: - Row styles, Garden Modern only

struct GardenRowButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Inner(configuration: configuration) }
    private struct Inner: View {
        @Environment(\.isEnabled) private var isEnabled
        let configuration: Configuration
        var body: some View {
            configuration.label
                .font(G.text(16, .semibold))
                .foregroundStyle(!isEnabled ? G.mut : (configuration.role == .destructive ? G.lateT : G.leafT))
                .frame(maxWidth: .infinity, minHeight: 41, alignment: .leading)
                .contentShape(Rectangle())
                .opacity(configuration.isPressed ? 0.6 : (isEnabled ? 1 : 0.6))
        }
    }
}

struct GardenRowLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 14) {
            configuration.icon.font(.system(size: 17, weight: .regular)).frame(width: 26)
            configuration.title
        }
    }
}

struct GardenLabeledValue: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        // Switches, dates and steppers use this layout too, so everything is centred on the row.
        HStack(spacing: 16) {
            configuration.label.foregroundStyle(G.ink)
            Spacer(minLength: 0)
            configuration.content.font(G.text(16, .semibold)).foregroundStyle(G.mut).monospacedDigit().multilineTextAlignment(.trailing)
        }
    }
}

struct GardenToggle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(isOn: configuration.$isOn) { configuration.label.foregroundStyle(G.ink) }
            .toggleStyle(.switch).tint(G.leaf)
    }
}

struct GardenDisclosure: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(G.spring(0.32, 0.86)) { configuration.isExpanded.toggle() }
            } label: {
                HStack {
                    configuration.label.foregroundStyle(G.ink)
                    Spacer()
                    Image(systemName: "chevron.down").font(.system(size: 14, weight: .semibold)).foregroundStyle(G.mut)
                        .rotationEffect(.degrees(configuration.isExpanded ? 180 : 0))
                }
            }
            if configuration.isExpanded { configuration.content }
        }
    }
}

// MARK: - Fields

extension View {
    /// Long text grows as you type in Garden Modern. Original keeps its fixed empty lines.
    @ViewBuilder func aspireLines(_ range: ClosedRange<Int>) -> some View {
        if AspireDesign.isModern { lineLimit(1...range.upperBound) } else { lineLimit(range) }
    }
}

/// A small label above its field.
struct AspireLabeled<Content: View>: View {
    private let label: String
    private let content: Content

    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        if AspireDesign.isModern {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(G.text(13.5)).foregroundStyle(G.mut)
                content.font(G.text(16.5, .semibold)).foregroundStyle(G.ink)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            content
        }
    }
}

/// The name on the left and the choice on the right.
struct AspirePicker<Value: Hashable, Options: View>: View {
    private let title: String
    @Binding private var selection: Value
    private let options: Options

    init(_ title: String, selection: Binding<Value>, @ViewBuilder options: () -> Options) {
        self.title = title
        _selection = selection
        self.options = options()
    }

    var body: some View {
        if AspireDesign.isModern {
            HStack(spacing: 12) {
                Text(title).foregroundStyle(G.ink)
                Spacer(minLength: 0)
                Picker(title, selection: $selection) { options }
                    .labelsHidden().pickerStyle(.menu).tint(G.leafT).padding(.trailing, -12)
            }
        } else {
            Picker(title, selection: $selection) { options }
        }
    }
}

/// A slider that names what it changes and shows the value.
struct AspireSlider: View {
    private let title: String
    @Binding private var value: Double
    private let range: ClosedRange<Double>

    init(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>) {
        self.title = title
        _value = value
        self.range = range
    }

    var body: some View {
        if AspireDesign.isModern {
            VStack(spacing: 2) {
                HStack {
                    Text(title).foregroundStyle(G.ink)
                    Spacer()
                    Text(value.formatted(.percent.precision(.fractionLength(0)))).font(G.text(15, .semibold)).monospacedDigit().foregroundStyle(G.mut)
                }
                Slider(value: $value, in: range) { Text(title) }.tint(G.leaf)
            }
        } else {
            Slider(value: $value, in: range) { Text(title) }
        }
    }
}

/// Monthly, one-time or project.
struct AspireCustomerTypePicker: View {
    @Binding var selection: CustomerType
    var body: some View {
        if AspireDesign.isModern {
            ForEach(CustomerType.allCases) { type in
                Button { G.tick(); withAnimation(G.spring(0.3, 0.86)) { selection = type } } label: {
                    HStack {
                        Label { Text(type.rawValue).foregroundStyle(G.ink) } icon: { Image(systemName: type.icon) }
                        Spacer()
                        if selection == type { Image(systemName: "checkmark").font(.system(size: 16, weight: .bold)) }
                    }
                }
                .accessibilityAddTraits(selection == type ? .isSelected : [])
            }
        } else {
            Picker("Type", selection: $selection) {
                ForEach(CustomerType.allCases) { type in
                    Label(type.rawValue, systemImage: type.icon).tag(type)
                }
            }
            .pickerStyle(.inline)
        }
    }
}

// MARK: - Bar buttons

/// Cancel or Close: a word in Original, a round cross in Garden Modern.
struct AspireCloseButton: View {
    private let title: String
    private let action: () -> Void
    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }
    var body: some View {
        if AspireDesign.isModern {
            Button(action: action) {
                Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundStyle(G.ink)
                    .frame(width: 38, height: 38).background(G.surf, in: Circle())
            }
            .buttonStyle(GardenPress())
            .accessibilityLabel(title)
        } else {
            Button(title, action: action)
        }
    }
}

/// Done or Save at the top right.
struct AspireBarButton: View {
    private let title: String
    private let action: () -> Void
    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }
    var body: some View {
        if AspireDesign.isModern {
            Button(action: action) { GardenCapsuleLabel(title: title) }.buttonStyle(GardenPress())
        } else {
            Button(title, action: action)
        }
    }
}
