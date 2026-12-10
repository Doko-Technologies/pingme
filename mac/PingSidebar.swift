import SwiftUI

struct PingSidebar: View {
    @ObservedObject var watcher: Watcher
    @Environment(\.pingTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: PingSpace.small) {
                Image(systemName: "bell.badge.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(PingTheme.onAccent)
                    .frame(width: 32, height: 32)
                    .background(PingTheme.deep, in: RoundedRectangle(cornerRadius: 9))
                    .accessibilityHidden(true)
                Text("PingMe").font(.system(size: 19, weight: .semibold)).tracking(-0.5)
            }
            .padding(.horizontal, PingSpace.small)
            .padding(.bottom, 27)

            VStack(spacing: 4) {
                ForEach(AppSection.allCases) { section in
                    PingNavigationItem(section: section, selected: watcher.section == section) {
                        watcher.section = section
                    }
                }
            }

            Spacer(minLength: PingSpace.large)
            Rectangle().fill(theme.border).frame(height: 1).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: PingSpace.xs) {
                PingStatus(title: watcher.scanning ? "Checking inbox" : watcher.settings.monitoring ? "Monitoring on" : "Monitoring paused",
                           tone: watcher.scanning ? .accent : watcher.settings.monitoring ? .positive : .neutral)
                if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                    Text("Version \(version)").font(PingType.detail).foregroundStyle(theme.subdued)
                }
            }
            .padding(.horizontal, PingSpace.xs)
            .padding(.top, PingSpace.medium)
        }
        .padding(PingSpace.medium)
        .padding(.top, PingSpace.xs)
        .frame(width: 178)
        .frame(maxHeight: .infinity)
        .background(theme.sidebar)
        .overlay(alignment: .trailing) { Rectangle().fill(theme.border).frame(width: 1).accessibilityHidden(true) }
    }
}

private struct PingNavigationItem: View {
    let section: AppSection
    let selected: Bool
    let action: () -> Void
    @Environment(\.pingTheme) private var theme

    var body: some View {
        Button(action: action) {
            HStack(spacing: PingSpace.small) {
                Image(systemName: section.icon)
                    .frame(width: 17)
                    .accessibilityHidden(true)
                Text(section.rawValue)
                Spacer(minLength: 0)
            }
            .font(PingType.label)
            .foregroundStyle(selected ? theme.accent : theme.subdued)
            .padding(.horizontal, PingSpace.small)
            .frame(height: 37)
            .background(selected ? theme.selection : Color.clear, in: RoundedRectangle(cornerRadius: 8))
            .overlay(alignment: .trailing) {
                if selected {
                    Capsule().fill(theme.accent).frame(width: 2, height: 16).padding(.trailing, 5)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
