import SwiftUI

/// Main window section for what the menu bar shows: a live preview, S/M/L presets, and a toggle per reading.
struct MenuBarSettingsSection: View {
    @ObservedObject var appState: AppState
    let theme: MmTheme

    var body: some View {
        let t = appState.t
        let width = appState.menuBarWidth
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle(theme: theme, text: t.menuBarSection)
                Spacer()
                Text(t.menuBarWidth(Int(width)))
                    .font(MmFont.mono(11.5))
                    .foregroundStyle(width > MenuBarFormat.notchFriendlyWidth ? theme.amber : theme.soft)
            }

            preview

            if width > MenuBarFormat.notchFriendlyWidth {
                Text(t.menuBarNotchWarning)
                    .font(MmFont.hand(12))
                    .foregroundStyle(theme.amber)
            }

            row(t.menuBarPresets) { DensityToggle(appState: appState, theme: theme) }
            row(t.menuBarShow) { itemGrid(t: t) }
        }
    }

    /// A strip of menu bar with the status item as it will look, next to stand-in system items.
    private var preview: some View {
        HStack(spacing: 12) {
            Spacer(minLength: 0)
            HStack(spacing: 3) {
                Image(nsImage: MenuBarFormat.gaugeIcon).renderingMode(.template)
                if !appState.menuBarItems.isEmpty {
                    // Plain text: the kerning that keeps network rates fixed-width only matters in the real menu bar.
                    Text(appState.menuBarText.string)
                        .font(Font(MenuBarFormat.font))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .foregroundStyle(theme.ink)
            .padding(.horizontal, 6)
            .frame(height: 20)
            .sketchBorder(theme.ink.opacity(0.8), id: "preview.item", lineWidth: 0.9, fill: theme.surface)

            Image(systemName: "wifi")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.soft)
            Text(Date.now, format: .dateTime.hour().minute())
                .font(Font(MenuBarFormat.font))
                .foregroundStyle(theme.soft)
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .sketchBorder(theme.border, id: "preview.bar", lineWidth: 0.8, dashed: true, fill: theme.surfaceMuted)
    }

    private func row<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(label)
                .font(MmFont.hand(12))
                .foregroundStyle(theme.soft)
                .frame(width: 64, alignment: .leading)
                .padding(.top, 1)
            content()
        }
    }

    private func itemGrid(t: Strings) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(MenuBarItem.allCases, id: \.self) { item in
                let selected = appState.menuBarItems.contains(item)
                Button {
                    appState.toggleMenuBarItem(item)
                } label: {
                    // Shown items are inked solid; hidden ones dashed, like hidden lines on a drawing.
                    Text((selected ? "✓ " : "") + name(of: item, t: t))
                        .font(MmFont.hand(12, bold: selected))
                        .foregroundStyle(selected ? theme.accent : theme.soft)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .frame(height: 22)
                        .contentShape(Rectangle())
                        .sketchBorder(selected ? theme.accent : theme.border, id: "item.\(item)",
                                      lineWidth: selected ? 1 : 0.8, dashed: !selected,
                                      fill: selected ? theme.selectionFill : nil)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func name(of item: MenuBarItem, t: Strings) -> String {
        switch item {
        case .cpu: return t.menuBarItemCPU
        case .memory: return t.menuBarItemMemory
        case .cpuTemp: return t.menuBarItemCPUTemp
        case .gpuTemp: return t.menuBarItemGPUTemp
        case .fanRPM: return t.menuBarItemFan
        case .power: return t.menuBarItemPower
        case .network: return t.menuBarItemNetwork
        case .mode: return t.menuBarItemMode
        }
    }
}
