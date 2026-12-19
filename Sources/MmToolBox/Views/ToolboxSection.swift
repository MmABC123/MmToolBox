import SwiftUI
import UniformTypeIdentifiers

/// The main window's tools, one dashed row each. For now one: open an archive to look inside and
/// extract parts of it (click to choose, or drop it here).
struct ToolboxSection: View {
    @ObservedObject var appState: AppState
    @ObservedObject var archives = ArchiveWindows.shared
    let theme: MmTheme

    var body: some View {
        let t = appState.t
        let isTargeted = archives.isDropTargeted
        Button {
            archives.chooseAndOpen()
        } label: {
            HStack(spacing: 9) {
                Image(systemName: "archivebox")
                    .font(.system(size: 15, weight: .light))
                    .foregroundStyle(theme.accent)
                Text(t.archiveTool)
                    .font(MmFont.hand(14, bold: true))
                    .foregroundStyle(theme.ink)
                Text(t.archiveDropHint)
                    .font(MmFont.hand(12))
                    .foregroundStyle(theme.soft)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("zip · 7z · rar · tar · gz · bz2 · xz · iso · pkg · cab")
        .sketchBorder(isTargeted ? theme.accent : theme.border, id: "toolbox.archive",
                      lineWidth: isTargeted ? 1.2 : 0.9, dashed: true,
                      fill: isTargeted ? theme.selectionFill : nil)
        .modifier(ArchiveDropTarget(archives: archives))
    }
}

/// Accepts archives dropped from Finder. Left off when rendering README images: ImageRenderer can't draw
/// the AppKit view a drop target needs.
private struct ArchiveDropTarget: ViewModifier {
    @ObservedObject var archives: ArchiveWindows

    func body(content: Content) -> some View {
        if AppState.isSnapshotMode {
            content
        } else {
            content.onDrop(of: [UTType.fileURL], isTargeted: $archives.isDropTargeted) { providers in
                archives.open(providers: providers)
            }
        }
    }
}
