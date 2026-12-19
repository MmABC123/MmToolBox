import SwiftUI
import UniformTypeIdentifiers

/// The main window's tools, side by side as dashed boxes: click one, or drop files on it.
struct ToolboxSection: View {
    @ObservedObject var appState: AppState
    @ObservedObject var archives = ArchiveWindows.shared
    let theme: MmTheme

    var body: some View {
        let t = appState.t
        HStack(spacing: 10) {
            tool(icon: "archivebox", title: t.archiveTool, hint: t.archiveDropHint, id: "toolbox.archive",
                 isTargeted: archives.isDropTargeted, action: archives.chooseAndOpen)
                .help("zip · 7z · rar · tar · gz · bz2 · xz · iso · pkg · cab")
                .modifier(DropTarget(isTargeted: $archives.isDropTargeted) { archives.open(providers: $0) })
            tool(icon: "doc.zipper", title: t.compressTool, hint: t.compressDropHint, id: "toolbox.compress",
                 isTargeted: archives.isCompressDropTargeted, action: archives.chooseAndCompress)
                .help("zip · 7z · tar.gz · tar.xz")
                .modifier(DropTarget(isTargeted: $archives.isCompressDropTargeted) { archives.compress(providers: $0) })
        }
    }

    private func tool(icon: String, title: String, hint: String, id: String, isTargeted: Bool,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .light))
                    .foregroundStyle(theme.accent)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(MmFont.hand(14, bold: true))
                        .foregroundStyle(theme.ink)
                    Text(hint)
                        .font(MmFont.hand(11.5))
                        .foregroundStyle(theme.soft)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sketchBorder(isTargeted ? theme.accent : theme.border, id: id,
                      lineWidth: isTargeted ? 1.2 : 0.9, dashed: true,
                      fill: isTargeted ? theme.selectionFill : nil)
    }
}

/// Accepts files dropped from Finder. Left off when rendering README images: ImageRenderer can't draw
/// the AppKit view a drop target needs.
private struct DropTarget: ViewModifier {
    @Binding var isTargeted: Bool
    let perform: ([NSItemProvider]) -> Bool

    func body(content: Content) -> some View {
        if AppState.isSnapshotMode {
            content
        } else {
            content.onDrop(of: [UTType.fileURL], isTargeted: $isTargeted, perform: perform)
        }
    }
}
