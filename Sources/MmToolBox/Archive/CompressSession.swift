import Foundation
import AppKit

/// One compress window: the chosen files, the options, and the job that writes the archive.
@MainActor
final class CompressSession: ObservableObject {
    enum ScanState: Equatable {
        case scanning
        case ready
    }

    enum State: Equatable {
        case idle
        case running(fraction: Double)
        case finished(URL, bytes: Int64, failed: Int, firstFailure: String?)
        case failed(String)
    }

    private static let formatKey = "compressFormat"

    @Published private(set) var sources: [URL] = []
    @Published private(set) var scanState: ScanState = .ready
    @Published private(set) var scan = CompressScan()
    @Published var format: CompressFormat {
        didSet {
            if !AppState.isSnapshotMode { UserDefaults.standard.set(format.rawValue, forKey: Self.formatKey) }
            resetFinished()
        }
    }
    /// The archive's name without its extension.
    @Published var name = ""
    @Published var destination: URL
    @Published var usesPassword = false {
        didSet { resetFinished() }
    }
    @Published var password = ""
    @Published var encryption: ZipEncryption = .aes256
    @Published var excludesClutter = true {
        didSet { if oldValue != excludesClutter { rescan() } }
    }
    @Published private(set) var state: State = .idle

    /// README screenshots only: the folder shown beside every item, in place of the real (temporary) one.
    var folderLabelOverride: String?

    private var scanToken: CancelToken?
    private var jobToken: CancelToken?
    /// Whether the user typed a name; until then it follows the chosen items.
    private var nameWasEdited = false
    private let defaultName: () -> String

    init(sources: [URL], defaultName: @escaping () -> String) {
        self.defaultName = defaultName
        format = UserDefaults.standard.string(forKey: Self.formatKey).flatMap(CompressFormat.init) ?? .zip
        destination = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        add(sources)
    }

    // MARK: - Items

    func add(_ urls: [URL]) {
        let known = Set(sources.map(\.standardizedFileURL))
        let new = urls.map(\.standardizedFileURL).filter { $0.isFileURL && !known.contains($0) }
        guard !new.isEmpty, !isRunning else { return }
        let wasEmpty = sources.isEmpty
        sources += new
        if wasEmpty, let first = sources.first {
            let folder = first.deletingLastPathComponent()
            if FileManager.default.isWritableFile(atPath: folder.path) { destination = folder }
        }
        refreshDefaultName()
        rescan()
    }

    func remove(_ url: URL) {
        guard !isRunning else { return }
        sources.removeAll { $0 == url }
        refreshDefaultName()
        rescan()
    }

    func chooseMore(message: String) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.message = message
        if panel.runModal() == .OK { add(panel.urls) }
    }

    func chooseDestination(prompt: String) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = destination
        panel.prompt = prompt
        if panel.runModal() == .OK, let chosen = panel.url { destination = chosen }
    }

    /// Called as the name field changes, so a typed name sticks when items are added later.
    func nameEdited() {
        nameWasEdited = true
        resetFinished()
    }

    /// One item: its own name, as Finder's Compress does (“Report.docx” → “Report.docx.zip”).
    /// Several: a generic name.
    private func refreshDefaultName() {
        guard !nameWasEdited || name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        nameWasEdited = false
        name = sources.count == 1 ? sources[0].lastPathComponent : defaultName()
    }

    private func rescan() {
        scanToken?.cancel()
        resetFinished()
        let token = CancelToken()
        scanToken = token
        scanState = .scanning
        let sources = self.sources, excluding = excludesClutter
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = try? CompressEngine.scan(sources, excludingClutter: excluding, cancel: token)
            Task { @MainActor in
                guard let self, self.scanToken === token, let result else { return }
                self.scan = result
                self.scanState = .ready
            }
        }
    }

    // MARK: - Compressing

    var isRunning: Bool {
        if case .running = state { return true }
        return false
    }

    var passwordInUse: Bool { usesPassword && format.supportsPassword }

    var canCompress: Bool {
        !sources.isEmpty && scanState == .ready && !scan.entries.isEmpty && !isRunning
            && (!passwordInUse || !password.isEmpty)
    }

    /// The name as typed, made safe for a file name, with the format's extension.
    var outputFileName: String {
        var base = name.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        if base.isEmpty || base.hasPrefix(".") { base = defaultName() + base }
        // Don't end up with “photos.zip.zip” when the name already carries the extension.
        let ext = "." + format.fileExtension
        if base.lowercased().hasSuffix(ext) { base = String(base.dropLast(ext.count)) }
        return base + ext
    }

    func compress() {
        guard canCompress else { return }
        let scan = self.scan, format = self.format, destination = self.destination
        let password = passwordInUse ? password : nil
        let encryption = self.encryption
        let finalName = outputFileName
        let token = CancelToken()
        jobToken = token
        state = .running(fraction: 0)
        let total = max(scan.totalBytes, 1)
        // Written under a hidden name first, so a half-made archive never looks finished.
        let partial = destination.appendingPathComponent(".\(UUID().uuidString).mmtoolbox-partial")

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var done: Int64 = 0
            var lastReport = Date.distantPast
            let result: Result<(URL, [(path: String, reason: String)]), ArchiveFailure>
            do {
                let failures = try CompressEngine.compress(scan, to: partial, format: format, password: password,
                                                           encryption: encryption, cancel: token) { bytes in
                    done += bytes
                    let now = Date()
                    if now.timeIntervalSince(lastReport) > 0.08 {
                        lastReport = now
                        let fraction = min(Double(done) / Double(total), 1)
                        Task { @MainActor in self?.updateProgress(fraction, token: token) }
                    }
                }
                let target = Self.uniqueURL(in: destination, fileName: finalName)
                try FileManager.default.moveItem(at: partial, to: target)
                result = .success((target, failures))
            } catch let failure as ArchiveFailure {
                result = .failure(failure)
            } catch {
                result = .failure(.writeFailed(error.localizedDescription))
            }
            if case .failure = result { try? FileManager.default.removeItem(at: partial) }
            Task { @MainActor in self?.finish(result) }
        }
    }

    func cancel() {
        jobToken?.cancel()
    }

    private func updateProgress(_ fraction: Double, token: CancelToken) {
        guard jobToken === token, isRunning else { return }
        state = .running(fraction: fraction)
    }

    private func finish(_ result: Result<(URL, [(path: String, reason: String)]), ArchiveFailure>) {
        jobToken = nil
        switch result {
        case .success(let (url, failures)):
            let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
            state = .finished(url, bytes: bytes, failed: failures.count,
                              firstFailure: failures.first.map { "\($0.path): \($0.reason)" })
        case .failure(.cancelled):
            state = .idle
        case .failure(.writeFailed(let message)), .failure(.unreadable(let message)):
            state = .failed(message)
        case .failure(let other):
            state = .failed("\(other)")
        }
    }

    func reveal() {
        if case .finished(let url, _, _, _) = state {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    private func resetFinished() {
        if case .finished = state { state = .idle }
        if case .failed = state { state = .idle }
    }

    nonisolated private static func uniqueURL(in folder: URL, fileName: String) -> URL {
        let fileManager = FileManager.default
        // “photos.tar.gz” → “photos 2.tar.gz”: the number goes before the whole archive extension.
        let lower = fileName.lowercased()
        let ext = CompressFormat.allCases.map { "." + $0.fileExtension }.first { lower.hasSuffix($0) } ?? ""
        let stem = String(fileName.dropLast(ext.count))
        var candidate = folder.appendingPathComponent(fileName)
        var number = 2
        while fileManager.fileExists(atPath: candidate.path)
                || (try? fileManager.destinationOfSymbolicLink(atPath: candidate.path)) != nil {
            candidate = folder.appendingPathComponent("\(stem) \(number)\(ext)")
            number += 1
        }
        return candidate
    }

    func close() {
        scanToken?.cancel()
        jobToken?.cancel()
    }
}
