import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// An archive drawn as a parts list: tick what to take out, preview anything first, extract.
struct ArchiveView: View {
    @ObservedObject var session: ArchiveSession
    @ObservedObject var appState: AppState
    @Environment(\.colorScheme) private var colorScheme

    private var theme: MmTheme { MmTheme(isDark: colorScheme == .dark) }

    var body: some View {
        let t = appState.t
        VStack(spacing: 0) {
            header(t)
                .padding(.horizontal, 20)
                .padding(.top, 32)
                .padding(.bottom, 10)
            divider("top")
            content(t)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            divider("bottom")
            footer(t)
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 16)
        }
        .frame(minWidth: 560, maxWidth: .infinity, minHeight: 400, maxHeight: .infinity)
        .draftingSheet(theme, id: "archive")
        // The sheet runs under the transparent title bar; the header leaves room for the traffic lights.
        .ignoresSafeArea()
    }

    private func divider(_ id: String) -> some View {
        SketchDivider(theme: theme, id: "archive." + id).padding(.horizontal, 9)
    }

    // MARK: Header

    private func header(_ t: Strings) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "archivebox")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(theme.accent)
            VStack(alignment: .leading, spacing: 3) {
                Text(session.displayName)
                    .font(MmFont.hand(18, bold: true))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if session.phase == .ready {
                    LetteringLabel(theme: theme, text: t.archiveSummary(
                        Self.formatLabel(session.formatName, url: session.url),
                        session.totalFiles, Self.bytes(session.totalSize)))
                }
            }
            Spacer(minLength: 8)
            if session.phase == .ready && session.totalFiles > 0 {
                SketchButton(theme: theme, title: t.selectAll, enabled: !session.isExtracting) {
                    session.setAllChecked(true)
                }
                SketchButton(theme: theme, title: t.selectNone, enabled: !session.isExtracting) {
                    session.setAllChecked(false)
                }
            }
        }
    }

    // MARK: List

    @ViewBuilder
    private func content(_ t: Strings) -> some View {
        switch session.phase {
        case .loading:
            note(t.archiveLoading, symbol: "hourglass", color: theme.soft)
        case .failed(let failure):
            note(Self.message(failure, t), symbol: "exclamationmark.triangle", color: theme.terracotta)
        case .ready where session.rows.isEmpty:
            note(t.archiveEmpty, symbol: "tray", color: theme.soft)
        case .ready:
            VStack(spacing: 0) {
                columnHeader(t)
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(session.rows) { row in
                                rowView(row.id).id(row.id)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 6)
                    }
                    .onChange(of: session.focused) { _, id in
                        if let id { proxy.scrollTo(id) }
                    }
                }
            }
        }
    }

    private func note(_ text: String, symbol: String, color: Color) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .light))
            Text(text)
                .font(MmFont.hand(14))
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(color)
        .padding(30)
    }

    private func columnHeader(_ t: Strings) -> some View {
        HStack(spacing: 6) {
            // Lines up with the names: chevron, checkbox and icon come first in each row.
            LetteringLabel(theme: theme, text: t.columnName)
                .padding(.leading, 66)
            Spacer()
            LetteringLabel(theme: theme, text: t.columnSize)
                .frame(width: 76, alignment: .trailing)
            LetteringLabel(theme: theme, text: t.columnModified)
                .frame(width: 124, alignment: .trailing)
        }
    }

    private func rowView(_ id: Int) -> some View {
        let node = session.nodes[id]
        let check = session.checkState(id)
        let isFocused = session.focused == id
        return HStack(spacing: 6) {
            Color.clear.frame(width: CGFloat(max(node.depth - 1, 0)) * 16, height: 1)
            if node.isDirectory && !node.isLeaf {
                Button {
                    session.focused = id
                    session.toggleExpanded(id)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(session.expanded.contains(id) ? 90 : 0))
                        .foregroundStyle(theme.soft)
                        .frame(width: 14, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Color.clear.frame(width: 14, height: 1)
            }
            MmCheckbox(theme: theme, isChecked: check == .on, isMixed: check == .mixed) {
                session.toggleChecked(id)
            }
            Image(systemName: Self.symbol(for: node))
                .font(.system(size: 12))
                .foregroundStyle(node.isDirectory ? theme.accent : theme.soft)
                .frame(width: 18)
            Text(node.name)
                .font(.system(size: 12.5))
                .foregroundStyle(check == .off ? theme.soft : theme.ink)
                .lineLimit(1)
                .truncationMode(.middle)
            if node.isEncrypted && !node.isDirectory {
                Image(systemName: "lock")
                    .font(.system(size: 9))
                    .foregroundStyle(theme.amber)
            }
            Spacer(minLength: 8)
            Text(node.isSymlink ? "→" : node.isDirectory && node.size == 0 ? "—" : Self.bytes(node.size))
                .font(MmFont.mono(10.5))
                .foregroundStyle(theme.soft)
                .frame(width: 76, alignment: .trailing)
            Text(node.modified.map(Self.dateFormatter.string(from:)) ?? "—")
                .font(MmFont.mono(10.5))
                .foregroundStyle(theme.soft)
                .lineLimit(1)
                .frame(width: 124, alignment: .trailing)
        }
        .padding(.horizontal, 6)
        .frame(height: 24)
        .background(isFocused ? theme.selectionFill : Color.clear)
        .overlay(alignment: .leading) {
            if isFocused {
                Rectangle().fill(theme.accent).frame(width: 2).padding(.vertical, 3)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            session.focused = id
            // The second click of a double-click arrives as its own tap with a click count of 2.
            if (NSApp.currentEvent?.clickCount ?? 1) >= 2 {
                if node.isDirectory { session.toggleExpanded(id) } else { session.preview(id) }
            }
        }
    }

    // MARK: Footer

    private func footer(_ t: Strings) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if session.passwordState != .none {
                passwordRow(t)
            }
            statusLine(t)
                .frame(minHeight: 18)
            HStack(spacing: 10) {
                LetteringLabel(theme: theme, text: t.extractTo)
                Button {
                    session.chooseDestination(prompt: t.chooseDestinationPrompt)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "folder")
                            .font(.system(size: 10))
                            .foregroundStyle(theme.accent)
                        Text((session.destination.path as NSString).abbreviatingWithTildeInPath)
                            .font(MmFont.mono(10.5))
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)
                            .truncationMode(.head)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(t.changeDestination)
                .disabled(session.isExtracting)
                SketchButton(theme: theme, title: t.changeDestination, enabled: !session.isExtracting) {
                    session.chooseDestination(prompt: t.chooseDestinationPrompt)
                }
                Spacer(minLength: 8)
                if session.phase == .ready {
                    Text(session.selectedFiles > 0
                         ? t.selectionSummary(session.selectedFiles, Self.bytes(session.selectedSize))
                         : t.nothingSelected)
                        .font(MmFont.hand(12))
                        .foregroundStyle(theme.soft)
                        .lineLimit(1)
                }
                if session.isExtracting {
                    SketchButton(theme: theme, title: t.cancel) { session.cancelExtraction() }
                } else {
                    SketchButton(theme: theme,
                                 title: session.selectedFiles == session.totalFiles ? t.extractAll : t.extractSelected,
                                 prominent: true,
                                 enabled: session.phase == .ready && session.selectedFiles > 0) {
                        session.extract()
                    }
                }
            }
        }
    }

    private func passwordRow(_ t: Strings) -> some View {
        let isWrong = session.passwordState == .wrong
        return HStack(spacing: 8) {
            Image(systemName: "lock")
                .font(.system(size: 11))
                .foregroundStyle(isWrong ? theme.terracotta : theme.amber)
            Text(isWrong ? t.passwordWrong : t.passwordRequired)
                .font(MmFont.hand(12.5))
                .foregroundStyle(isWrong ? theme.terracotta : theme.ink)
            SecureField(t.password, text: $session.password)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .frame(width: 180)
                .sketchBorder(theme.border, id: "archive.password", lineWidth: 0.8, fill: theme.surface)
                .onSubmit { session.submitPassword() }
            SketchButton(theme: theme, title: t.ok, enabled: !session.password.isEmpty) {
                session.submitPassword()
            }
            Spacer()
        }
    }

    @ViewBuilder
    private func statusLine(_ t: Strings) -> some View {
        switch session.extraction {
        case .running(let fraction):
            HStack(spacing: 10) {
                Text(t.extracting(Int((fraction * 100).rounded())))
                    .font(MmFont.hand(12.5))
                    .foregroundStyle(theme.ink)
                MmLinearMeter(theme: theme, ratio: fraction, tint: theme.accent, id: "archive.progress")
            }
        case .finished(let top, _, let failed, let firstFailure):
            HStack(spacing: 10) {
                Text("✓ " + t.extractedTo(top.lastPathComponent))
                    .font(MmFont.hand(12.5, bold: true))
                    .foregroundStyle(theme.accent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                SketchButton(theme: theme, title: t.showInFinder) { session.revealExtracted() }
                if failed > 0 {
                    Text(t.extractFailures(failed))
                        .font(MmFont.hand(12))
                        .foregroundStyle(theme.terracotta)
                        .help(firstFailure ?? "")
                }
                Spacer(minLength: 0)
            }
        case .failed(let failure):
            Text(Self.message(failure, t))
                .font(MmFont.hand(12.5))
                .foregroundStyle(theme.terracotta)
                .lineLimit(2)
        case .idle:
            if session.isPreparingPreview {
                Text(t.preparingPreview)
                    .font(MmFont.hand(12))
                    .foregroundStyle(theme.soft)
            } else if let error = session.previewError {
                Text(t.previewFailed(error))
                    .font(MmFont.hand(12))
                    .foregroundStyle(theme.terracotta)
                    .lineLimit(1)
            } else if session.phase == .ready && !session.rows.isEmpty {
                Text(t.listHint)
                    .font(MmFont.hand(12))
                    .foregroundStyle(theme.soft)
            }
        }
    }

    // MARK: Formatting

    /// One fixed, compact form in both languages: the region's own format can run to “2026/12/19 上午10:24”,
    /// which doesn't fit the column.
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()

    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowsNonnumericFormatting = false  // “0 KB”, not “Zero KB”
        return formatter
    }()

    static func bytes(_ count: Int64) -> String {
        byteFormatter.string(fromByteCount: count)
    }

    static func message(_ failure: ArchiveFailure, _ t: Strings) -> String {
        switch failure {
        case .passwordRequired, .wrongPassword: return t.archiveHeaderPassword
        case .unreadable(let detail): return t.archiveUnreadable(detail)
        case .writeFailed(let detail): return t.archiveWriteFailed(detail)
        case .cancelled: return ""
        }
    }

    /// libarchive's format names are long (“ZIP 2.0 (deflation)”, “POSIX pax interchange format”).
    static func formatLabel(_ name: String, url: URL) -> String {
        let lower = name.lowercased()
        if lower.hasPrefix("zip") { return "ZIP" }
        if lower.contains("7-zip") { return "7Z" }
        if lower.hasPrefix("rar") { return "RAR" }
        if lower.contains("tar") || lower.contains("pax") {
            let ext = url.pathExtension.lowercased()
            return ext == "tar" || ext.isEmpty ? "TAR" : "TAR." + ext.uppercased()
        }
        if lower.hasPrefix("iso") { return "ISO" }
        return name.split(separator: " ").first.map { String($0).uppercased() } ?? name
    }

    static func symbol(for node: ArchiveNode) -> String {
        if node.isSymlink { return "link" }
        if node.isDirectory { return "folder" }
        let ext = (node.name as NSString).pathExtension
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else { return "doc" }
        if type.conforms(to: .image) { return "photo" }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return "film" }
        if type.conforms(to: .audio) { return "music.note" }
        if type.conforms(to: .pdf) { return "doc.richtext" }
        if type.conforms(to: .archive) || type.conforms(to: .diskImage) { return "archivebox" }
        if type.conforms(to: .sourceCode) || type.conforms(to: .script) { return "chevron.left.forwardslash.chevron.right" }
        if type.conforms(to: .text) { return "doc.text" }
        if type.conforms(to: .application) || type.conforms(to: .applicationBundle) { return "app" }
        return "doc"
    }
}

/// A small pencil-boxed button; `prominent` inks it in blue for the main action.
struct SketchButton: View {
    let theme: MmTheme
    let title: String
    var prominent = false
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(MmFont.hand(prominent ? 13.5 : 12.5, bold: true))
                .foregroundStyle(enabled ? (prominent ? theme.accent : theme.ink) : theme.soft.opacity(0.55))
                .lineLimit(1)
                .padding(.horizontal, prominent ? 12 : 8)
                .padding(.vertical, prominent ? 4 : 2)
                .contentShape(Rectangle())
                .sketchBorder(enabled && prominent ? theme.accent : theme.border, id: "button." + title,
                              lineWidth: prominent ? 1.1 : 0.8,
                              fill: enabled && prominent ? theme.selectionFill : nil)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}
