import SwiftUI

public struct MenuBarPopoverView: View {
    @ObservedObject var appState: AppState
    let onOpenWindow: () -> Void
    let onOpenArchive: () -> Void
    let onCompress: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    public init(appState: AppState, onOpenWindow: @escaping () -> Void, onOpenArchive: @escaping () -> Void = {},
                onCompress: @escaping () -> Void = {}) {
        self.appState = appState
        self.onOpenWindow = onOpenWindow
        self.onOpenArchive = onOpenArchive
        self.onCompress = onCompress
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
                toolButton("archivebox", help: appState.t.openArchive, action: onOpenArchive)
                toolButton("doc.zipper", help: appState.t.compressMenu, action: onCompress)
                    .padding(.trailing, 4)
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

    /// The toolbox, as small icons: there's no room for their names next to the language switch.
    private func toolButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .light))
                .foregroundStyle(theme.accent)
                .frame(width: 24, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
