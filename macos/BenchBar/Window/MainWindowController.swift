import AppKit
import Observation
import SwiftUI

/// The BenchBar window (benches, sites, apps, profiles, the first run wizard).
///
/// BenchBar is an "accessory" app (LSUIElement): no Dock icon, and macOS
/// will not bring its windows to the front. While this window is open the
/// app becomes a regular app (WindowPresence counts the open windows).
///
/// The window is kept when closed (`isReleasedWhenClosed = false`), and its
/// SwiftUI views with it: they never see onDisappear on a close. So the
/// store hears of the window from here (`onSight`): open, close, occlusion
/// (minimized, covered, another Space) and the page shown.
final class MainWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    let router = WindowRouter()
    private let makeView: (WindowRouter) -> MainWindowView
    /// Shown and not closed since (a minimized window stays open).
    private var isShown = false
    /// Every change of what the store should know; the store ignores repeats.
    var onSight: ((WindowSight) -> Void)?
    /// The window became the key window.
    var onKey: (() -> Void)?

    init(makeView: @escaping (WindowRouter) -> MainWindowView) {
        self.makeView = makeView
        super.init()
        observeRouter()
    }

    /// On screen: open and not minimized.
    var isVisible: Bool { window?.isVisible == true }

    func show(_ pane: WindowPane? = nil, tab: BenchTab? = nil, repair: Bool = false) {
        if pane == .wizard { router.showWizard() } else if let pane { router.pane = pane }
        if let tab { router.benchTab = tab; router.sidebarSite = nil }
        if repair { router.repairRequested = true }
        if window == nil {
            let window = Self.makeWindow(makeView(router))
            window.delegate = self
            window.setFrameAutosaveName("BenchBarWindow")
            window.center()
            self.window = window
        }
        if window?.isVisible != true { WindowPresence.opened() }
        if let window { WindowPresence.bringForward(window) }
        isShown = true
        report()
    }

    /// The window around its view, not yet on screen. Its minimum size is the
    /// minimum size of the view (`contentMinSize`), so a view that asks for
    /// more than a screen makes a window that cannot be made smaller.
    static func makeWindow(_ view: some View) -> NSWindow {
        let hosting = NSHostingController(rootView: view)
        // only a minimum: the default also follows the ideal size of each
        // pane, so the window jumped wider on General
        hosting.sizingOptions = [.minSize]
        let window = NSWindow(contentViewController: hosting)
        window.title = "BenchBar"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.toolbarStyle = .unified
        window.setContentSize(NSSize(width: 860, height: 600))
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        return window
    }

    func windowWillClose(_ notification: Notification) {
        WindowPresence.closed()
        isShown = false
        report()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        onKey?()
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        report()
    }

    /// Tells the store what it needs: is the window open, can any of it be
    /// seen, and which bench's Overview (with the charts) does it show.
    private func report() {
        let visible = isShown && window?.occlusionState.contains(.visible) == true
        var overview: String?
        if case .bench(let path) = router.pane, router.benchTab == .overview { overview = path }
        onSight?(WindowSight(isOpen: isShown, isVisible: visible, overview: overview))
    }

    /// The page shown decides which bench's charts sample. Observation fires
    /// once per registration, so it registers again each time.
    private func observeRouter() {
        withObservationTracking {
            _ = router.pane
            _ = router.benchTab
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.report()
                self?.observeRouter()
            }
        }
    }
}
