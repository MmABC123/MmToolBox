import SwiftUI

public struct MenuBarPopoverView: View {
    @ObservedObject var appState: AppState
    let onOpenWindow: () -> Void
    let onOpenArchive: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    public init(appState: AppState, onOpenWindow: @escaping () -> Void, onOpenArchive: @escaping () -> Void = {}) {
        self.appState = appState
        self.onOpenWindow = onOpenWindow
        self.onOpenArchive = onOpenArchive
    }

    private var theme: MmTheme { MmTheme(isDark: colorScheme == .dark) }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            MetricRow(appState: appState, theme: theme)
            NetworkRow(appState: appState, theme: theme)
            InsightRow(appState: appState, theme: theme)
            SketchDivider(theme: theme, id: "popover.fan")
            FanControlSection(appState: appState, theme: theme)
            SketchDivider(theme: theme, id: "popover.footer")
            FooterBar(appState: appState, theme: theme)
            HStack(spacing: 8) {
                LanguageToggle(appState: appState, theme: theme)
                Spacer()
                Button(action: onOpenArchive) {
                    Text(appState.t.openArchive)
                        .font(MmFont.hand(13, bold: true))
                        .foregroundStyle(theme.soft)
                }
                .buttonStyle(.plain)
                Button(action: onOpenWindow) {
                    Text("↗ " + appState.t.openWindow)
                        .font(MmFont.hand(13, bold: true))
                        .foregroundStyle(theme.accent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .frame(width: 308)
        .draftingSheet(theme, id: "popover")
    }
}
