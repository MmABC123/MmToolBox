import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// The compress window: what goes in, how it's packed, where it goes.
struct CompressView: View {
    @ObservedObject var session: CompressSession
    @ObservedObject var appState: AppState
    @Environment(\.colorScheme) private var colorScheme

    private var theme: MmTheme { MmTheme(isDark: colorScheme == .dark) }
    private let labelWidth: CGFloat = 70

    var body: some View {
        let t = appState.t
        VStack(spacing: 0) {
            header(t)
                .padding(.horizontal, 20)
                .padding(.top, 32)
                .padding(.bottom, 10)
            divider("top")
            itemList(t)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
                    ArchiveWindows.loadFileURLs(providers) { session.add($0) }
                }
            divider("options")
            options(t)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            divider("bottom")
            footer(t)
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 16)
        }
        .frame(minWidth: 540, maxWidth: .infinity, minHeight: 500, maxHeight: .infinity)
        .draftingSheet(theme, id: "compress")
        .ignoresSafeArea()
    }

    private func divider(_ id: String) -> some View {
        SketchDivider(theme: theme, id: "compress." + id).padding(.horizontal, 9)
    }

    // MARK: Header and list

    private func header(_ t: Strings) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "doc.zipper")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(theme.accent)
            VStack(alignment: .leading, spacing: 3) {
                Text(t.compressTool)
                    .font(MmFont.hand(18, bold: true))
                    .foregroundStyle(theme.ink)
                if !session.sources.isEmpty {
                    LetteringLabel(theme: theme, text: session.scanState == .scanning
                        ? t.compressScanning
                        : t.compressSummary(session.sources.count, session.scan.fileCount,
                                            ArchiveView.bytes(session.scan.totalBytes)))
                }
            }
            Spacer(minLength: 8)
            SketchButton(theme: theme, title: t.addItems, enabled: !session.isRunning) {
                session.chooseMore(message: t.chooseFilesMessage)
            }
        }
    }

    @ViewBuilder
    private func itemList(_ t: Strings) -> some View {
        if session.sources.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "tray.and.arrow.down")
                    .font(.system(size: 22, weight: .light))
                Text(t.compressEmpty)
                    .font(MmFont.hand(14))
            }
            .foregroundStyle(theme.soft)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(session.sources, id: \.self) { url in
                        itemRow(url, t)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
        }
    }

    private func itemRow(_ url: URL, _ t: Strings) -> some View {
        let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        let bytes = session.scan.bytesPerSource[url]
        return HStack(spacing: 8) {
            Image(systemName: isDirectory ? "folder" : "doc")
                .font(.system(size: 12))
                .foregroundStyle(isDirectory ? theme.accent : theme.soft)
                .frame(width: 18)
            Text(url.lastPathComponent)
                .font(.system(size: 12.5))
                .foregroundStyle(theme.ink)
                .lineLimit(1)
                .truncationMode(.middle)
            Text(session.folderLabelOverride ?? (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                .font(MmFont.mono(10))
                .foregroundStyle(theme.soft)
                .lineLimit(1)
                .truncationMode(.head)
            Spacer(minLength: 8)
            Text(bytes.map(ArchiveView.bytes) ?? "…")
                .font(MmFont.mono(10.5))
                .foregroundStyle(theme.soft)
                .frame(width: 76, alignment: .trailing)
            Button {
                session.remove(url)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(theme.soft)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(t.removeItem)
            .disabled(session.isRunning)
        }
        .padding(.horizontal, 6)
        .frame(height: 26)
    }

    // MARK: Options

    private func options(_ t: Strings) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            optionRow(t.formatLabel) {
                SketchSegments(theme: theme, id: "compress.format",
                               options: CompressFormat.allCases.map { ($0.label, $0) },
                               selected: session.format, segmentWidth: 58) { session.format = $0 }
                    .disabled(session.isRunning)
            }
            optionRow(t.fileNameLabel) {
                HStack(spacing: 4) {
                    TextField("", text: Binding(get: { session.name },
                                                set: { session.name = $0; session.nameEdited() }))
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .frame(maxWidth: 280)
                        .sketchBorder(theme.border, id: "compress.name", lineWidth: 0.8, fill: theme.surface)
                        .disabled(session.isRunning)
                    Text("." + session.format.fileExtension)
                        .font(MmFont.mono(11))
                        .foregroundStyle(theme.soft)
                }
            }
            optionRow(t.saveTo) {
                HStack(spacing: 10) {
                    Text((session.destination.path as NSString).abbreviatingWithTildeInPath)
                        .font(MmFont.mono(10.5))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                        .truncationMode(.head)
                    SketchButton(theme: theme, title: t.changeDestination, enabled: !session.isRunning) {
                        session.chooseDestination(prompt: t.chooseDestinationPrompt)
                    }
                }
            }
            passwordOptions(t)
            HStack(spacing: 8) {
                MmCheckbox(theme: theme, isChecked: session.excludesClutter) { session.excludesClutter.toggle() }
                    .disabled(session.isRunning)
                Text(t.excludeClutter)
                    .font(MmFont.hand(12.5))
                    .foregroundStyle(theme.ink)
            }
        }
    }

    private func optionRow<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 10) {
            LetteringLabel(theme: theme, text: label)
                .frame(width: labelWidth, alignment: .leading)
            content()
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func passwordOptions(_ t: Strings) -> some View {
        let supported = session.format.supportsPassword
        HStack(spacing: 8) {
            MmCheckbox(theme: theme, isChecked: session.passwordInUse) { session.usesPassword.toggle() }
                .disabled(!supported || session.isRunning)
                .opacity(supported ? 1 : 0.4)
            Text(t.usePassword)
                .font(MmFont.hand(12.5))
                .foregroundStyle(supported ? theme.ink : theme.soft)
            if !supported {
                Text(t.passwordZipOnly)
                    .font(MmFont.hand(11.5))
                    .foregroundStyle(theme.soft)
            } else if session.usesPassword {
                SecureField(t.password, text: $session.password)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .frame(width: 150)
                    .sketchBorder(theme.border, id: "compress.password", lineWidth: 0.8, fill: theme.surface)
                    .disabled(session.isRunning)
                SketchSegments(theme: theme, id: "compress.encryption",
                               options: [(t.encryptionAES, ZipEncryption.aes256), (t.encryptionZipCrypto, .zipCrypto)],
                               selected: session.encryption, segmentWidth: 84) { session.encryption = $0 }
                    .disabled(session.isRunning)
            }
            Spacer(minLength: 0)
        }
        if session.passwordInUse {
            Text(session.encryption == .aes256 ? t.encryptionAESNote : t.encryptionZipCryptoNote)
                .font(MmFont.hand(11.5))
                .foregroundStyle(session.encryption == .aes256 ? theme.soft : theme.amber)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 24)
        }
    }

    // MARK: Footer

    private func footer(_ t: Strings) -> some View {
        HStack(spacing: 10) {
            statusLine(t)
            Spacer(minLength: 8)
            if session.isRunning {
                SketchButton(theme: theme, title: t.cancel) { session.cancel() }
            } else {
                SketchButton(theme: theme, title: t.compressButton, prominent: true, enabled: session.canCompress) {
                    session.compress()
                }
            }
        }
        .frame(minHeight: 28)
    }

    @ViewBuilder
    private func statusLine(_ t: Strings) -> some View {
        switch session.state {
        case .running(let fraction):
            HStack(spacing: 10) {
                Text(t.compressing(Int((fraction * 100).rounded())))
                    .font(MmFont.hand(12.5))
                    .foregroundStyle(theme.ink)
                MmLinearMeter(theme: theme, ratio: fraction, tint: theme.accent, id: "compress.progress")
            }
        case .finished(let url, let bytes, let failed, let firstFailure):
            HStack(spacing: 10) {
                Text("✓ " + t.compressedTo(url.lastPathComponent, ArchiveView.bytes(bytes)))
                    .font(MmFont.hand(12.5, bold: true))
                    .foregroundStyle(theme.accent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                SketchButton(theme: theme, title: t.showInFinder) { session.reveal() }
                if failed > 0 {
                    Text(t.compressFailures(failed))
                        .font(MmFont.hand(12))
                        .foregroundStyle(theme.terracotta)
                        .lineLimit(1)
                        .help(firstFailure ?? "")
                }
            }
        case .failed(let message):
            Text(t.compressFailed(message))
                .font(MmFont.hand(12.5))
                .foregroundStyle(theme.terracotta)
                .lineLimit(2)
        case .idle:
            if session.passwordInUse && session.password.isEmpty {
                Text(t.passwordNeededToCompress)
                    .font(MmFont.hand(12))
                    .foregroundStyle(theme.soft)
            }
        }
    }
}
