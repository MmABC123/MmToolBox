import AppKit
import SwiftUI
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private static let windowAutosaveName = "MmMainWindow"

    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var mainWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()
    private var signalSources: [DispatchSourceSignal] = []
    private var appearanceObservation: NSKeyValueObservation?
    private let appState = AppState.shared
    private var didFinishLaunching = false
    /// Archives Finder asked us to open while the app was still starting.
    private var archivesToOpen: [URL] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu bar first: no Dock icon until a window is opened.
        NSApp.setActivationPolicy(.accessory)
        applyApplicationIcon()
        routeTerminationSignals()
        ArchiveEngine.prepareLocale()
        ArchiveWindows.removeStalePreviews()
        ArchiveWindows.shared.onWindowsChanged = { [weak self] closing in
            self?.refreshActivationPolicy(closing: closing)
        }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item
        if let button = item.button {
            button.font = MenuBarFormat.font
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        updateTitle()

        let hosting = NSHostingController(
            rootView: MenuBarPopoverView(appState: appState, onOpenWindow: { [weak self] in
                self?.popover.performClose(nil)
                self?.showMainWindow()
            }, onOpenArchive: { [weak self] in
                self?.popover.performClose(nil)
                ArchiveWindows.shared.chooseAndOpen()
            }, onCompress: { [weak self] in
                self?.popover.performClose(nil)
                ArchiveWindows.shared.chooseAndCompress()
            })
        )
        hosting.sizingOptions = .preferredContentSize
        popover.contentViewController = hosting
        popover.behavior = .transient
        popover.animates = true

        // objectWillChange fires before the new values land; hop to the next run loop pass to read them.
        appState.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateTitle() }
            .store(in: &cancellables)

        // Swap the Dock icon when the Mac switches between light and dark.
        appearanceObservation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            Task { @MainActor in self?.applyApplicationIcon() }
        }

        appState.$isWindowPinned
            .sink { [weak self] pinned in self?.mainWindow?.level = pinned ? .floating : .normal }
            .store(in: &cancellables)

        didFinishLaunching = true
        if !archivesToOpen.isEmpty {
            ArchiveWindows.shared.open(archivesToOpen)
            archivesToOpen = []
        }
    }

    /// Finder's Open With, a double-click when MmToolBox is the default, or a drop on the Dock icon.
    func application(_ application: NSApplication, open urls: [URL]) {
        let files = urls.filter(\.isFileURL)
        if didFinishLaunching {
            ArchiveWindows.shared.open(files)
        } else {
            archivesToOpen += files
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Never leave fans pinned at a manual or smart speed after we quit.
        // Also restore in auto once we've written anything: a manual/curve write may still be in flight.
        if appState.fanMode != .auto || appState.fanService.hasIssuedCommands {
            _ = appState.fanService.restoreAutomaticModeNow()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    // MARK: - Main window

    private func showMainWindow() {
        if mainWindow == nil {
            let hosting = NSHostingController(rootView: MainWindowView(appState: appState))
            hosting.sizingOptions = .preferredContentSize

            let window = NSWindow(contentViewController: hosting)
            window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.title = "MmToolBox"
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.delegate = self
            if !window.setFrameUsingName(Self.windowAutosaveName) {
                window.center()
            }
            window.setFrameAutosaveName(Self.windowAutosaveName)
            mainWindow = window
        }

        mainWindow?.level = appState.isWindowPinned ? .floating : .normal
        NSApp.setActivationPolicy(.regular)
        applyApplicationIcon()
        mainWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        refreshActivationPolicy(closing: notification.object as? NSWindow)
    }

    /// In the Dock while any window is open; back to menu-bar-only once the last one closes.
    private func refreshActivationPolicy(closing: NSWindow?) {
        let windows = [mainWindow].compactMap { $0 } + ArchiveWindows.shared.windows
        let anyOpen = windows.contains { $0 !== closing && $0.isVisible }
        if anyOpen {
            if NSApp.activationPolicy() != .regular {
                NSApp.setActivationPolicy(.regular)
                applyApplicationIcon()
            }
        } else {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    // MARK: - Status item

    /// Left click toggles the popover; right click opens the window.
    @objc private func statusItemClicked(_ sender: AnyObject?) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            popover.performClose(sender)
            showMainWindow()
        } else {
            togglePopover(sender)
        }
    }

    private func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            paintPopoverChrome(isDark: button.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
        }
    }

    /// NSPopover draws its own material behind the content, which shows in the arrow. Lay the sheet color
    /// over that frame so the arrow belongs to the drawing (paper in light mode, blueprint blue in dark).
    private func paintPopoverChrome(isDark: Bool) {
        guard let frameView = popover.contentViewController?.view.window?.contentView?.superview else { return }
        let identifier = NSUserInterfaceItemIdentifier("MmToolBoxSheetBackground")
        let backing = frameView.subviews.first { $0.identifier == identifier } ?? {
            let view = NSView(frame: frameView.bounds)
            view.identifier = identifier
            view.autoresizingMask = [.width, .height]
            view.wantsLayer = true
            frameView.addSubview(view, positioned: .below, relativeTo: nil)
            return view
        }()
        backing.layer?.backgroundColor = MmTheme.sheetNSColor(isDark: isDark).cgColor
    }

    /// Text and fixed width of the status item; called after every state change.
    private func updateTitle() {
        guard let item = statusItem, let button = item.button else { return }
        let text = NSMutableAttributedString()
        if !appState.menuBarItems.isEmpty {
            text.append(NSAttributedString(string: " ", attributes: [.font: MenuBarFormat.font]))
            text.append(appState.menuBarText)
        }
        if !button.attributedTitle.isEqual(to: text) { button.attributedTitle = text }
        if button.image == nil { button.image = MenuBarFormat.gaugeIcon }
        button.imagePosition = text.length == 0 ? .imageOnly : .imageLeading
        let width = appState.menuBarWidth
        if item.length != width { item.length = width }
    }

    /// Explicitly sets `applicationIconImage` so the Dock tile refreshes immediately when
    /// switching from `.accessory` to `.regular` (and bypasses stale LaunchServices caches).
    /// Also picks the icon for the Mac's appearance: the drafting-paper icon in light mode, the blueprint
    /// one in dark mode (Finder always shows the paper icon from the bundle).
    private func applyApplicationIcon() {
        let isDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        guard let url = Bundle.main.url(forResource: isDark ? "AppIcon-Dark" : "AppIcon", withExtension: "icns")
                ?? Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
              let icon = NSImage(contentsOf: url) else {
            return
        }
        NSApp.applicationIconImage = icon
        NSApp.dockTile.display()
    }

    /// `kill` / `pkill` send SIGTERM, which skips applicationWillTerminate by default and would
    /// leave fans pinned. Route it through a normal terminate so fans go back to automatic.
    private func routeTerminationSignals() {
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            signalSources.append(source)
        }
    }
}

let app = NSApplication.shared
let arguments = CommandLine.arguments
if let index = arguments.firstIndex(of: "--snapshot"), index + 1 < arguments.count {
    // Developer tool: `MmToolBox --snapshot <dir> [secondsOfHistory]` renders README images and exits.
    let directory = URL(fileURLWithPath: arguments[index + 1])
    let delay = (index + 2 < arguments.count ? Double(arguments[index + 2]) : nil) ?? 0
    app.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated {
        AppState.isSnapshotMode = true
        SnapshotRenderer.run(outputDirectory: directory, delay: delay)
    }
    app.run()
} else {
    let delegate = MainActor.assumeIsolated { AppDelegate() }
    app.delegate = delegate
    app.run()
}
