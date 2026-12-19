import AppKit
import SwiftUI
import Quartz
import UniformTypeIdentifiers

/// Opens archives, and the compressor, in windows of their own: from Finder's Open With, the Dock icon,
/// the main window's drop boxes or the menu bar popover.
@MainActor
final class ArchiveWindows: NSObject, ObservableObject {
    static let shared = ArchiveWindows()

    /// The main window's drop boxes light up while something is dragged over them.
    @Published var isDropTargeted = false
    @Published var isCompressDropTargeted = false

    /// Told when a window opens or is about to close (with that window), so the app can show or hide its
    /// Dock icon.
    var onWindowsChanged: ((NSWindow?) -> Void)?

    private var controllers: [ArchiveWindowController] = []
    private var compressors: [CompressWindowController] = []

    var windows: [NSWindow] { controllers.map(\.window) + compressors.map(\.window) }

    func open(_ urls: [URL]) {
        for url in urls {
            if let existing = controllers.first(where: { $0.session.url.standardizedFileURL == url.standardizedFileURL }) {
                existing.window.makeKeyAndOrderFront(nil)
                continue
            }
            let controller = ArchiveWindowController(url: url) { [weak self] closing in
                self?.controllers.removeAll { $0 === closing }
                self?.onWindowsChanged?(closing.window)
            }
            controllers.append(controller)
            controller.show(cascadingFrom: controllers.dropLast().last?.window)
        }
        onWindowsChanged?(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func chooseAndOpen() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.message = AppState.shared.t.openArchiveMessage
        if panel.runModal() == .OK {
            open(panel.urls)
        }
    }

    /// Archives dropped on the main window's Unarchive box.
    func open(providers: [NSItemProvider]) -> Bool {
        Self.loadFileURLs(providers) { ArchiveWindows.shared.open($0) }
    }

    // MARK: Compressing

    /// A new compress window holding `urls` (it may start empty and be filled by dropping files on it).
    func compress(_ urls: [URL]) {
        let controller = CompressWindowController(sources: urls) { [weak self] closing in
            self?.compressors.removeAll { $0 === closing }
            self?.onWindowsChanged?(closing.window)
        }
        compressors.append(controller)
        controller.show(cascadingFrom: windows.dropLast().last)
        onWindowsChanged?(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func chooseAndCompress() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.message = AppState.shared.t.chooseFilesMessage
        if panel.runModal() == .OK {
            compress(panel.urls)
        }
    }

    /// Files and folders dropped on the main window's Compress box: all of them go in one archive.
    func compress(providers: [NSItemProvider]) -> Bool {
        Self.loadFileURLs(providers) { ArchiveWindows.shared.compress($0) }
    }

    /// Collects the file URLs of a drop, then hands them over together on the main thread.
    @discardableResult
    static func loadFileURLs(_ providers: [NSItemProvider], then handle: @escaping @MainActor ([URL]) -> Void) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty else { return false }
        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [(Int, URL)] = []
        for (index, provider) in fileProviders.enumerated() {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url, url.isFileURL {
                    lock.lock(); urls.append((index, url)); lock.unlock()
                }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            let ordered = urls.sorted { $0.0 < $1.0 }.map(\.1)
            guard !ordered.isEmpty else { return }
            MainActor.assumeIsolated { handle(ordered) }
        }
        return true
    }

    /// Clears Quick Look copies left by a previous run that didn't close its windows.
    static func removeStalePreviews() {
        try? FileManager.default.removeItem(at: ArchiveSession.previewRoot)
    }
}

/// The window for one archive: keyboard navigation and Quick Look, like a Finder list.
@MainActor
final class ArchiveWindowController: NSObject, NSWindowDelegate, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    let session: ArchiveSession
    let window: ArchiveWindow
    private var previewURL: URL?
    private let onClose: (ArchiveWindowController) -> Void

    init(url: URL, onClose: @escaping (ArchiveWindowController) -> Void) {
        session = ArchiveSession(url: url)
        self.onClose = onClose
        let hosting = NSHostingController(rootView: ArchiveView(session: session, appState: AppState.shared))
        hosting.sizingOptions = []
        window = ArchiveWindow(contentViewController: hosting)
        super.init()

        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = url.lastPathComponent
        window.representedURL = url
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 700, height: 560))
        window.contentMinSize = NSSize(width: 560, height: 400)
        window.delegate = self
        window.controller = self

        session.onPreviewReady = { [weak self] url in self?.showPreview(url) }
    }

    func show(cascadingFrom previous: NSWindow?) {
        if let previous {
            window.setFrameTopLeftPoint(previous.cascadeTopLeft(from: NSPoint(x: previous.frame.minX, y: previous.frame.maxY)))
        } else {
            window.center()
        }
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(),
           panel.isVisible, panel.dataSource === self {
            panel.orderOut(nil)
        }
        session.close()
        onClose(self)
    }

    // MARK: Keyboard

    /// Space previews, arrows move and open folders, Return ticks or unticks.
    func handleKey(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 49: togglePreview(); return true
        case 125: session.moveFocus(by: 1); refreshOpenPreview(); return true
        case 126: session.moveFocus(by: -1); refreshOpenPreview(); return true
        case 123: session.collapseOrGoUp(); return true
        case 124: session.expandFocused(); return true
        case 36, 76: session.toggleFocusedChecked(); return true
        default: return false
        }
    }

    // MARK: Quick Look

    private var isPreviewVisible: Bool {
        QLPreviewPanel.sharedPreviewPanelExists() && (QLPreviewPanel.shared()?.isVisible ?? false)
    }

    func togglePreview() {
        if isPreviewVisible {
            QLPreviewPanel.shared()?.orderOut(nil)
        } else {
            session.previewFocused()
        }
    }

    /// With Quick Look open, moving through the list previews each file in turn.
    private func refreshOpenPreview() {
        if isPreviewVisible { session.previewFocused() }
    }

    private func showPreview(_ url: URL) {
        previewURL = url
        guard let panel = QLPreviewPanel.shared() else { return }
        if panel.isVisible {
            panel.reloadData()
        } else {
            panel.makeKeyAndOrderFront(nil)
        }
        // The panel finds its controller through the key window's responder chain (ArchiveWindow below).
        // If no window claimed it, say, the app isn't active yet, feed it directly.
        if panel.currentController == nil {
            panel.dataSource = self
            panel.delegate = self
            panel.reloadData()
        }
    }

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { previewURL == nil ? 0 : 1 }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        MainActor.assumeIsolated { previewURL as NSURL? }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard let event, event.type == .keyDown else { return false }
        return MainActor.assumeIsolated { handleKey(event) }
    }
}

/// Hands Quick Look and the list's keys to its controller.
final class ArchiveWindow: NSWindow {
    weak var controller: ArchiveWindowController?

    override func keyDown(with event: NSEvent) {
        // Leave keys alone while the password field is being typed in.
        if firstResponder is NSText || !(controller?.handleKey(event) ?? false) {
            super.keyDown(with: event)
        }
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        true
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = controller
        panel.delegate = controller
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
    }
}

/// The window for one compress job.
@MainActor
final class CompressWindowController: NSObject, NSWindowDelegate {
    let session: CompressSession
    let window: NSWindow
    private let onClose: (CompressWindowController) -> Void

    init(sources: [URL], onClose: @escaping (CompressWindowController) -> Void) {
        session = CompressSession(sources: sources) { AppState.shared.t.defaultArchiveName }
        self.onClose = onClose
        let hosting = NSHostingController(rootView: CompressView(session: session, appState: AppState.shared))
        hosting.sizingOptions = []
        window = NSWindow(contentViewController: hosting)
        super.init()

        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = AppState.shared.t.compressTool
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 620, height: 600))
        window.contentMinSize = NSSize(width: 540, height: 500)
        window.delegate = self
    }

    func show(cascadingFrom previous: NSWindow?) {
        if let previous {
            window.setFrameTopLeftPoint(previous.cascadeTopLeft(from: NSPoint(x: previous.frame.minX, y: previous.frame.maxY)))
        } else {
            window.center()
        }
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        session.close()
        onClose(self)
    }
}
