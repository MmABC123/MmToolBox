import Foundation
import AppKit

/// A file or folder in the archive's tree. Folders the archive never lists on their own (only implied by
/// the paths inside them) have no `item`.
struct ArchiveNode: Sendable {
    let name: String
    let parent: Int?
    let depth: Int
    var children: [Int] = []
    var isDirectory: Bool
    var item: Int?
    var size: Int64 = 0
    var modified: Date?
    var isEncrypted = false
    var isSymlink = false
    /// Files (and empty folders) at or under this node: what a checkbox stands for.
    var leafCount = 0

    var isLeaf: Bool { children.isEmpty }
}

/// The archive's entries as a tree, built off the main thread. Node 0 is the (unnamed) root.
struct ArchiveTree: Sendable {
    var nodes: [ArchiveNode]

    init(listing: ArchiveListing) {
        nodes = [ArchiveNode(name: "", parent: nil, depth: 0, isDirectory: true)]
        var childByName: [[String: Int]] = [[:]]

        for item in listing.items where !item.isAppleDoubleJunk && !item.components.isEmpty {
            var current = 0
            for (position, name) in item.components.enumerated() {
                let isLast = position == item.components.count - 1
                if let existing = childByName[current][name] {
                    current = existing
                } else {
                    let id = nodes.count
                    nodes.append(ArchiveNode(name: name, parent: current, depth: nodes[current].depth + 1,
                                             isDirectory: !isLast || item.kind == .directory))
                    childByName.append([:])
                    nodes[current].children.append(id)
                    childByName[current][name] = id
                    current = id
                }
            }
            // A later entry with the same path replaces the earlier one, as it would on disk.
            guard nodes[current].isDirectory == (item.kind == .directory) else { continue }
            nodes[current].item = item.index
            nodes[current].modified = item.modified
            nodes[current].isEncrypted = item.isEncrypted
            nodes[current].isSymlink = item.kind == .symlink
            if item.kind != .directory { nodes[current].size = item.size ?? 0 }
        }

        // Folders first, then names in Finder order.
        let names = nodes.map { (isDirectory: $0.isDirectory, name: $0.name) }
        for id in nodes.indices where nodes[id].children.count > 1 {
            nodes[id].children.sort { a, b in
                if names[a].isDirectory != names[b].isDirectory { return names[a].isDirectory }
                return names[a].name.localizedStandardCompare(names[b].name) == .orderedAscending
            }
        }
        // Sizes and counts summed bottom-up (children always come after their parent).
        for id in stride(from: nodes.count - 1, through: 0, by: -1) {
            let node = nodes[id]
            guard node.isDirectory, !node.children.isEmpty else {
                nodes[id].leafCount = 1
                continue
            }
            nodes[id].size = node.children.reduce(0) { $0 + nodes[$1].size }
            nodes[id].leafCount = node.children.reduce(0) { $0 + nodes[$1].leafCount }
            nodes[id].isEncrypted = node.children.contains { nodes[$0].isEncrypted }
        }
        if nodes[0].children.isEmpty { nodes[0].leafCount = 0 }
    }
}

struct ArchiveRow: Identifiable, Equatable {
    let id: Int
}

enum CheckState {
    case off, mixed, on
}

/// One open archive: its tree, which parts are ticked, and the extraction and preview jobs.
@MainActor
final class ArchiveSession: ObservableObject {
    enum Phase: Equatable {
        case loading
        case ready
        case failed(ArchiveFailure)
    }

    enum ExtractionState: Equatable {
        case idle
        case running(fraction: Double)
        case finished(URL, extracted: Int, failed: Int, firstFailure: String?)
        case failed(ArchiveFailure)
    }

    enum PasswordState: Equatable {
        case none
        case required
        case wrong
    }

    private enum PendingAction {
        case extract
        case preview(Int)
    }

    let url: URL
    @Published private(set) var phase: Phase = .loading
    @Published private(set) var formatName = ""
    @Published private(set) var nodes: [ArchiveNode] = []
    @Published private(set) var rows: [ArchiveRow] = []
    @Published private(set) var expanded: Set<Int> = []
    @Published private(set) var selectedCounts: [Int] = []
    @Published var focused: Int?
    @Published var destination: URL
    @Published private(set) var extraction: ExtractionState = .idle
    @Published private(set) var passwordState: PasswordState = .none
    @Published var password = ""
    @Published private(set) var hasEncryptedItems = false
    @Published private(set) var isPreparingPreview = false
    @Published private(set) var previewError: String?

    /// Called on the main thread with a temporary copy of the file to show in Quick Look.
    var onPreviewReady: ((URL) -> Void)?

    private var listing: ArchiveListing?
    private var pending: PendingAction?
    private var extractionToken: CancelToken?
    private let previewDirectory: URL
    private let loadToken = CancelToken()

    init(url: URL) {
        self.url = url
        let folder = url.deletingLastPathComponent()
        destination = FileManager.default.isWritableFile(atPath: folder.path)
            ? folder
            : FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        previewDirectory = ArchiveSession.previewRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        load()
    }

    /// Temporary copies made for Quick Look; emptied at launch and when a window closes.
    static let previewRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent("MmToolBox-preview", isDirectory: true)

    var displayName: String { url.lastPathComponent }

    // MARK: - Loading

    private func load() {
        let url = self.url, token = loadToken
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result: Result<(ArchiveListing, ArchiveTree), ArchiveFailure>
            do {
                let listing = try ArchiveEngine.list(url, password: nil, cancel: token)
                result = .success((listing, ArchiveTree(listing: listing)))
            } catch let failure as ArchiveFailure {
                result = .failure(failure)
            } catch {
                result = .failure(.unreadable(error.localizedDescription))
            }
            Task { @MainActor in self?.finishLoading(result) }
        }
    }

    private func finishLoading(_ result: Result<(ArchiveListing, ArchiveTree), ArchiveFailure>) {
        switch result {
        case .failure(let failure):
            phase = .failed(failure)
        case .success(let (listing, tree)):
            self.listing = listing
            formatName = listing.formatName
            hasEncryptedItems = listing.hasEncryptedItems
            if hasEncryptedItems { passwordState = .required }
            nodes = tree.nodes
            selectedCounts = tree.nodes.map(\.leafCount)  // everything ticked to start with
            var open: Set<Int> = []
            // A single top folder is opened so the first view shows what's actually in the archive.
            if let only = nodes[0].children.first, nodes[0].children.count == 1, nodes[only].isDirectory {
                open.insert(only)
            }
            expanded = open
            rebuildRows()
            focused = rows.first?.id
            phase = .ready
        }
    }

    // MARK: - Tree display

    var totalFiles: Int { nodes.first?.leafCount ?? 0 }
    var totalSize: Int64 { nodes.first?.size ?? 0 }
    var selectedFiles: Int { selectedCounts.first ?? 0 }

    var selectedSize: Int64 {
        var total: Int64 = 0
        for (id, node) in nodes.enumerated() where node.isLeaf && id != 0 && selectedCounts[id] > 0 {
            total += node.size
        }
        return total
    }

    func checkState(_ id: Int) -> CheckState {
        let count = selectedCounts[id]
        if count == 0 { return .off }
        return count >= nodes[id].leafCount ? .on : .mixed
    }

    func toggleExpanded(_ id: Int) {
        guard nodes[id].isDirectory, !nodes[id].children.isEmpty else { return }
        if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
        rebuildRows()
    }

    func setExpanded(_ id: Int, _ open: Bool) {
        guard nodes[id].isDirectory, !nodes[id].children.isEmpty, expanded.contains(id) != open else { return }
        toggleExpanded(id)
    }

    private func rebuildRows() {
        var result: [ArchiveRow] = []
        func visit(_ id: Int) {
            for child in nodes[id].children {
                result.append(ArchiveRow(id: child))
                if expanded.contains(child) { visit(child) }
            }
        }
        if !nodes.isEmpty { visit(0) }
        rows = result
    }

    /// Up / down / left / right from the keyboard, like a Finder list.
    func moveFocus(by step: Int) {
        guard !rows.isEmpty else { return }
        let current = focused.flatMap { id in rows.firstIndex { $0.id == id } } ?? (step > 0 ? -1 : rows.count)
        focused = rows[min(max(current + step, 0), rows.count - 1)].id
    }

    func collapseOrGoUp() {
        guard let id = focused else { return }
        if expanded.contains(id) {
            setExpanded(id, false)
        } else if let parent = nodes[id].parent, parent != 0 {
            focused = parent
        }
    }

    func expandFocused() {
        guard let id = focused else { return }
        setExpanded(id, true)
    }

    // MARK: - Selection

    func toggleChecked(_ id: Int) {
        guard extractionIsIdle else { return }
        setChecked(id, checkState(id) != .on)
    }

    func toggleFocusedChecked() {
        if let focused { toggleChecked(focused) }
    }

    func setAllChecked(_ on: Bool) {
        guard extractionIsIdle, !nodes.isEmpty else { return }
        setChecked(0, on)
    }

    private func setChecked(_ id: Int, _ on: Bool) {
        var counts = selectedCounts
        func fill(_ node: Int) -> Int {
            let count = nodes[node].isLeaf ? (on ? nodes[node].leafCount : 0)
                                           : nodes[node].children.reduce(0) { $0 + fill($1) }
            counts[node] = count
            return count
        }
        let before = counts[id]
        let delta = fill(id) - before
        var ancestor = nodes[id].parent
        while let parent = ancestor {
            counts[parent] += delta
            ancestor = nodes[parent].parent
        }
        selectedCounts = counts
        if case .finished = extraction { extraction = .idle }
    }

    private var extractionIsIdle: Bool {
        if case .running = extraction { return false }
        return true
    }

    // MARK: - Extraction

    var isExtracting: Bool { !extractionIsIdle }

    func chooseDestination(prompt: String) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = destination
        panel.prompt = prompt
        if panel.runModal() == .OK, let chosen = panel.url {
            destination = chosen
        }
    }

    func extract() {
        guard phase == .ready, extractionIsIdle, selectedFiles > 0, let listing else { return }
        guard let plan = makePlan() else { return }
        let url = self.url, password = currentPassword
        let token = CancelToken()
        extractionToken = token
        extraction = .running(fraction: 0)
        let total = max(plan.bytes, 1)

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var done: Int64 = 0
            var lastReport = Date.distantPast
            let result: Result<ExtractionReport, ArchiveFailure>
            do {
                if plan.wrapsInFolder {
                    try FileManager.default.createDirectory(at: plan.top, withIntermediateDirectories: true)
                }
                let report = try ArchiveEngine.extract(url, listing: listing, targets: plan.targets, password: password,
                                                       cancel: token) { bytes in
                    done += bytes
                    let now = Date()
                    if now.timeIntervalSince(lastReport) > 0.08 {
                        lastReport = now
                        let fraction = min(Double(done) / Double(total), 1)
                        Task { @MainActor in self?.updateProgress(fraction, token: token) }
                    }
                }
                result = .success(report)
            } catch let failure as ArchiveFailure {
                result = .failure(failure)
            } catch {
                result = .failure(.writeFailed(error.localizedDescription))
            }
            if case .failure = result {
                // Nothing half-written is left behind; the top item was created by this extraction.
                try? FileManager.default.removeItem(at: plan.top)
            }
            Task { @MainActor in self?.finishExtraction(result, top: plan.top) }
        }
    }

    func cancelExtraction() {
        extractionToken?.cancel()
    }

    private func updateProgress(_ fraction: Double, token: CancelToken) {
        guard extractionToken === token, case .running = extraction else { return }
        extraction = .running(fraction: fraction)
    }

    private func finishExtraction(_ result: Result<ExtractionReport, ArchiveFailure>, top: URL) {
        extractionToken = nil
        switch result {
        case .success(let report):
            if passwordState == .wrong { passwordState = .required }
            extraction = .finished(top, extracted: report.extractedCount, failed: report.failures.count,
                                   firstFailure: report.failures.first.map { "\($0.path): \($0.reason)" })
        case .failure(.cancelled):
            extraction = .idle
        case .failure(let failure) where failure == .passwordRequired || failure == .wrongPassword:
            extraction = .idle
            pending = .extract
            passwordState = failure == .wrongPassword ? .wrong : .required
        case .failure(let failure):
            extraction = .failed(failure)
        }
    }

    func revealExtracted() {
        if case .finished(let top, _, _, _) = extraction {
            NSWorkspace.shared.activateFileViewerSelecting([top])
        }
    }

    private struct Plan {
        var targets: [Int: URL]
        var top: URL
        var wrapsInFolder: Bool
        var bytes: Int64
    }

    /// Where every ticked entry goes. Paths are kept from the deepest folder the ticked items share, so
    /// ticking one file deep inside gives just that file. One item ends up at the destination as itself;
    /// several go in a new folder named after the archive. Either way the name is new (“name 2” if taken).
    private func makePlan() -> Plan? {
        var roots: [Int] = []
        func collect(_ id: Int) {
            switch checkState(id) {
            case .off: return
            case .on where id != 0: roots.append(id)
            default: nodes[id].children.forEach(collect)
            }
        }
        collect(0)
        guard !roots.isEmpty else { return nil }

        func chain(_ id: Int) -> [Int] {
            var result: [Int] = []
            var current: Int? = id
            while let node = current, node != 0 {
                result.insert(node, at: 0)
                current = nodes[node].parent
            }
            return result
        }
        // Deepest folder containing every root.
        var base = chain(nodes[roots[0]].parent ?? 0)
        for root in roots.dropFirst() {
            let other = chain(nodes[root].parent ?? 0)
            base = Array(zip(base, other).prefix { $0 == $1 }.map(\.0))
        }
        let baseDepth = base.count

        var leaves: [(id: Int, relative: [String])] = []
        func gather(_ id: Int, _ path: [String]) {
            let path = path + [nodes[id].name]
            if nodes[id].isLeaf {
                if selectedCounts[id] > 0 { leaves.append((id, path)) }
            } else {
                nodes[id].children.forEach { gather($0, path) }
            }
        }
        for root in roots {
            let ancestors = chain(root).dropLast().dropFirst(baseDepth).map { nodes[$0].name }
            gather(root, Array(ancestors))
        }

        let topNames = Set(leaves.compactMap(\.relative.first))
        let fileManager = FileManager.default
        var targets: [Int: URL] = [:]
        var bytes: Int64 = 0
        let top: URL
        let wraps = topNames.count != 1
        if wraps {
            top = uniqueURL(in: destination, name: archiveBaseName, isDirectory: true, fileManager: fileManager)
        } else {
            let name = topNames.first!
            let isDirectory = leaves.count > 1 || leaves[0].relative.count > 1 || nodes[leaves[0].id].isDirectory
            top = uniqueURL(in: destination, name: name, isDirectory: isDirectory, fileManager: fileManager)
        }
        for leaf in leaves {
            guard let item = nodes[leaf.id].item else { continue }
            var target = top
            let rest = wraps ? leaf.relative : Array(leaf.relative.dropFirst())
            for part in rest { target.appendPathComponent(part) }
            targets[item] = target
            bytes += nodes[leaf.id].size
        }
        return Plan(targets: targets, top: top, wrapsInFolder: wraps, bytes: bytes)
    }

    /// The archive's name without its archive extensions: “photos.tar.gz” → “photos”.
    private var archiveBaseName: String {
        let archiveExtensions: Set<String> = ["zip", "7z", "rar", "tar", "gz", "tgz", "bz2", "tbz", "tbz2", "xz", "txz",
                                              "zst", "lz", "lzma", "z", "cpio", "iso", "xar", "cab", "lha", "lzh", "jar"]
        var name = url.lastPathComponent
        while case let ext = (name as NSString).pathExtension.lowercased(), archiveExtensions.contains(ext) {
            name = (name as NSString).deletingPathExtension
        }
        return name.isEmpty ? "Archive" : name
    }

    private func uniqueURL(in folder: URL, name: String, isDirectory: Bool, fileManager: FileManager) -> URL {
        let stem = isDirectory ? name : (name as NSString).deletingPathExtension
        let ext = isDirectory ? "" : (name as NSString).pathExtension
        var candidate = folder.appendingPathComponent(name)
        var number = 2
        while fileManager.fileExists(atPath: candidate.path) || isSymlink(candidate) {
            let numbered = ext.isEmpty || stem.isEmpty ? "\(name) \(number)" : "\(stem) \(number).\(ext)"
            candidate = folder.appendingPathComponent(numbered)
            number += 1
        }
        return candidate
    }

    private func isSymlink(_ url: URL) -> Bool {
        (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil
    }

    // MARK: - Password

    private var currentPassword: String? {
        password.isEmpty ? nil : password
    }

    /// The password field's OK: retries whatever was stopped for want of it.
    func submitPassword() {
        guard !password.isEmpty else { return }
        let action = pending
        pending = nil
        if passwordState == .wrong { passwordState = .required }
        switch action {
        case .extract: extract()
        case .preview(let id): preview(id)
        case nil: break
        }
    }

    // MARK: - Quick Look

    func previewFocused() {
        if let focused { preview(focused) }
    }

    func preview(_ id: Int) {
        guard phase == .ready, let listing, id < nodes.count else { return }
        let node = nodes[id]
        guard !node.isDirectory, !node.isSymlink, let index = node.item,
              listing.items[index].kind == .file else { return }
        let url = self.url, password = currentPassword
        let folder = previewDirectory.appendingPathComponent("\(index)", isDirectory: true)
        let target = folder.appendingPathComponent(node.name)
        if FileManager.default.fileExists(atPath: target.path) {
            onPreviewReady?(target)
            return
        }
        isPreparingPreview = true
        previewError = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var failure: ArchiveFailure?
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let report = try ArchiveEngine.extract(url, listing: listing, targets: [index: target], password: password,
                                                       cancel: CancelToken()) { _ in }
                if let first = report.failures.first { failure = .unreadable(first.reason) }
            } catch let error as ArchiveFailure {
                failure = error
            } catch {
                failure = .writeFailed(error.localizedDescription)
            }
            if failure != nil { try? FileManager.default.removeItem(at: folder) }
            Task { @MainActor in self?.finishPreview(id, target: target, failure: failure) }
        }
    }

    private func finishPreview(_ id: Int, target: URL, failure: ArchiveFailure?) {
        isPreparingPreview = false
        switch failure {
        case nil:
            if passwordState == .wrong { passwordState = .required }
            onPreviewReady?(target)
        case .passwordRequired?, .wrongPassword?:
            pending = .preview(id)
            passwordState = failure == .wrongPassword ? .wrong : .required
        case .unreadable(let message)?, .writeFailed(let message)?:
            previewError = message
        case .cancelled?:
            break
        }
    }

    // MARK: - Closing

    func close() {
        loadToken.cancel()
        extractionToken?.cancel()
        try? FileManager.default.removeItem(at: previewDirectory)
    }
}
