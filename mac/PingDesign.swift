import SwiftUI

enum PingAppearance: String, CaseIterable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

struct PingTheme {
    let dark: Bool

    static let violet = color(0x8B5CF6)
    static let deep = color(0x6D28D9)
    static let lavender = color(0xC4B5FD)
    static let onAccent = color(0xF5F3FF)

    var background: Color { tone(0x100E18, 0xF7F5FC) }
    var sidebar: Color { tone(0x151221, 0xEFEBF8) }
    var surface: Color { tone(0x1C1928, 0xFFFFFF) }
    var input: Color { tone(0x151220, 0xFBF9FF) }
    var border: Color { tone(0x302A40, 0xDED7EB) }
    var text: Color { tone(0xF5F3FF, 0x231936) }
    var subdued: Color { tone(0xA8A0BA, 0x5E536F) }
    var accent: Color { dark ? Self.lavender : Self.deep }
    var controlAccent: Color { dark ? Self.violet : Self.deep }
    var selection: Color { tone(0x30234D, 0xE9DFFF) }
    var positive: Color { tone(0x84D8B5, 0x18633F) }
    var attention: Color { tone(0xF3C58D, 0x815019) }
    var danger: Color { tone(0xFFAEB8, 0xA23251) }

    private func tone(_ darkValue: UInt32, _ lightValue: UInt32) -> Color {
        Self.color(dark ? darkValue : lightValue)
    }

    private static func color(_ rgb: UInt32) -> Color {
        Color(red: Double((rgb >> 16) & 255) / 255,
              green: Double((rgb >> 8) & 255) / 255,
              blue: Double(rgb & 255) / 255)
    }
}

extension EnvironmentValues {
    var pingTheme: PingTheme { PingTheme(dark: colorScheme == .dark) }
}

enum PingSpace {
    static let xs: CGFloat = 6
    static let small: CGFloat = 10
    static let medium: CGFloat = 16
    static let large: CGFloat = 24
    static let page: CGFloat = 30
    static let compactCard: CGFloat = 13
    static let compactSection: CGFloat = 20
}

enum PingType {
    static let title = Font.system(size: 29, weight: .semibold)
    static let section = Font.system(size: 16, weight: .semibold)
    static let label = Font.system(size: 13, weight: .semibold)
    static let body = Font.system(size: 13)
    static let detail = Font.system(size: 12)
}

struct PingButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, quiet }
    var kind: Kind = .secondary

    @Environment(\.pingTheme) private var theme
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: ButtonStyleConfiguration) -> some View {
        configuration.label
            .font(PingType.label)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .foregroundStyle(kind == .primary ? PingTheme.onAccent : theme.text)
            .background(kind == .primary ? PingTheme.deep : kind == .secondary ? theme.surface : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                if kind == .secondary {
                    RoundedRectangle(cornerRadius: 8).strokeBorder(theme.border)
                }
            }
            .opacity(enabled ? (configuration.isPressed ? 0.78 : 1) : 0.45)
            .contentShape(RoundedRectangle(cornerRadius: 8))
    }
}

struct PingCard<Content: View>: View {
    @Environment(\.pingTheme) private var theme
    var padding: CGFloat = PingSpace.medium
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(theme.border).allowsHitTesting(false) }
    }
}

struct PingPage<Content: View>: View {
    var compact = false
    @Environment(\.pingTheme) private var theme
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: compact ? PingSpace.compactSection : PingSpace.large) { content }
                .frame(maxWidth: 1040, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, PingSpace.page)
                .padding(.vertical, compact ? 25 : PingSpace.page)
        }
        .background(theme.background)
    }
}

struct PingHeading: View {
    let title: String
    var detail: String? = nil
    @Environment(\.pingTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(PingType.title).tracking(-0.6).accessibilityAddTraits(.isHeader)
            if let detail { Text(detail).font(PingType.body).foregroundStyle(theme.subdued) }
        }
    }
}

struct PingStatus: View {
    enum Tone { case accent, positive, attention, neutral }
    let title: String
    var tone: Tone = .neutral
    @Environment(\.pingTheme) private var theme

    private var color: Color {
        switch tone {
        case .accent: return theme.accent
        case .positive: return theme.positive
        case .attention: return theme.attention
        case .neutral: return theme.subdued
        }
    }

    var body: some View {
        HStack(spacing: PingSpace.xs) {
            Circle().fill(color).frame(width: 6, height: 6).accessibilityHidden(true)
            Text(title).font(PingType.detail.weight(.semibold))
        }
        .foregroundStyle(color)
    }
}

struct PingTag: View {
    let title: String
    var icon: String? = nil
    @Environment(\.pingTheme) private var theme

    var body: some View {
        HStack(spacing: 5) {
            if let icon { Image(systemName: icon).accessibilityHidden(true) }
            Text(title)
        }
        .font(PingType.detail)
        .foregroundStyle(theme.accent)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(theme.selection, in: RoundedRectangle(cornerRadius: 6))
    }
}

struct PingSettingsGroup<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder var content: Content
    @Environment(\.pingTheme) private var theme

    var body: some View {
        PingCard(padding: PingSpace.compactSection) {
            VStack(alignment: .leading, spacing: PingSpace.compactCard) {
                Label(title, systemImage: icon)
                    .font(PingType.section)
                    .foregroundStyle(theme.accent)
                    .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: PingSpace.small) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct PingEmpty: View {
    let title: String
    let detail: String
    let icon: String
    @Environment(\.pingTheme) private var theme

    var body: some View {
        VStack(alignment: .center, spacing: PingSpace.small) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(theme.accent)
                .frame(width: 44, height: 44)
                .background(theme.selection, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            Text(title).font(PingType.section)
            Text(detail).font(PingType.body).foregroundStyle(theme.subdued).multilineTextAlignment(.center)
        }
        .padding(.vertical, PingSpace.large)
        .frame(maxWidth: .infinity)
    }
}

struct PingInput<Content: View>: View {
    var label: String? = nil
    @ViewBuilder var content: (FocusState<Bool>.Binding) -> Content
    @Environment(\.pingTheme) private var theme
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: PingSpace.xs) {
            if let label { Text(label).font(PingType.label) }
            content($focused)
                .font(PingType.body)
                .tint(theme.accent)
                .textFieldStyle(.plain)
                .padding(.horizontal, PingSpace.small)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.input, in: RoundedRectangle(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(focused ? theme.accent : theme.border, lineWidth: focused ? 2 : 1)
                        .allowsHitTesting(false)
                }
        }
    }
}

struct PingToggleStyle: ToggleStyle {
    var checkbox = false
    var showsLabel = true

    func makeBody(configuration: ToggleStyleConfiguration) -> some View {
        Control(configuration: configuration, checkbox: checkbox, showsLabel: showsLabel)
    }

    private struct Control: View {
        let configuration: ToggleStyleConfiguration
        let checkbox: Bool
        let showsLabel: Bool
        @Environment(\.pingTheme) private var theme
        @Environment(\.isEnabled) private var enabled
        @FocusState private var focused: Bool

        var body: some View {
            Button { configuration.isOn.toggle() } label: {
                HStack(spacing: PingSpace.medium) {
                    if showsLabel {
                        configuration.label
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    indicator
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focused($focused)
            .opacity(enabled ? 1 : 0.5)
            .accessibilityRepresentation {
                Toggle(isOn: configuration.$isOn) { configuration.label }
                    .toggleStyle(.switch)
            }
        }

        private var indicator: some View {
            let on = configuration.isOn
            let radius: CGFloat = checkbox ? 4 : 11
            return RoundedRectangle(cornerRadius: radius)
                .fill(on ? PingTheme.deep : theme.input)
                .overlay {
                    RoundedRectangle(cornerRadius: radius)
                        .strokeBorder(focused ? theme.accent : on ? theme.controlAccent : theme.border,
                                      lineWidth: focused ? 2 : 1)
                }
                .overlay(alignment: checkbox ? .center : on ? .trailing : .leading) {
                    if checkbox {
                        if on {
                            Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                                .foregroundStyle(PingTheme.onAccent)
                        }
                    } else {
                        Circle().fill(on ? PingTheme.onAccent : theme.subdued)
                            .frame(width: 12, height: 12).padding(.horizontal, 3)
                    }
                }
                .frame(width: checkbox ? 18 : 32, height: 18)
                .accessibilityHidden(true)
        }
    }
}

struct PingSegments<Option: Hashable>: View {
    let label: String
    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String
    @Environment(\.pingTheme) private var theme
    @FocusState private var focused: Option?

    var body: some View {
        HStack(spacing: 3) {
            ForEach(options, id: \.self) { option in
                Button { selection = option } label: {
                    Text(title(option))
                        .font(PingType.label)
                        .foregroundStyle(selection == option ? theme.accent : theme.subdued)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(selection == option ? theme.selection : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 5))
                        .overlay {
                            if focused == option {
                                RoundedRectangle(cornerRadius: 5).strokeBorder(theme.accent, lineWidth: 2)
                                    .allowsHitTesting(false)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focused($focused, equals: option)
                .accessibilityAddTraits(selection == option ? .isSelected : [])
            }
        }
        .padding(3)
        .background(theme.input, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(theme.border).allowsHitTesting(false) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

struct PingSheet<Content: View, Footer: View>: View {
    let width: CGFloat
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer
    @Environment(\.pingTheme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .vertical) {
                sheetContent
                ScrollView { sheetContent }
            }
            .frame(maxHeight: 385)
            Rectangle().fill(theme.border).frame(height: 1).accessibilityHidden(true)
            footer.padding(.horizontal, PingSpace.compactSection).padding(.vertical, PingSpace.compactCard)
        }
        .frame(width: width)
        .foregroundStyle(theme.text)
        .background(theme.background)
    }

    private var sheetContent: some View {
        VStack(alignment: .leading, spacing: PingSpace.compactCard) { content }
            .padding(PingSpace.compactSection)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
