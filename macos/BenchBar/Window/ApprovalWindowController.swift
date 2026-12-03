import AppKit
import SwiftUI

/// One small window per approval request, opened from its notification or the menu bar item. A
/// window is the person's to close: closing it leaves the request open (the agent still waits,
/// and the menu bar item opens it again) until it ran out or somebody answers it.
///
/// Like the log windows it turns the app into a regular app while it is open (`WindowPresence`).
final class ApprovalWindowController: NSObject, NSWindowDelegate {
    private var windows: [String: (window: NSWindow, model: ApprovalSheetModel)] = [:]
    private let answer: (ApprovalRequest, ApprovalAnswer) async -> ApprovalOutcome

    init(answer: @escaping (ApprovalRequest, ApprovalAnswer) async -> ApprovalOutcome) {
        self.answer = answer
    }

    /// The request's sheet, in front. A request already open in a window comes forward instead.
    func show(_ request: ApprovalRequest) {
        if let entry = windows[request.id] {
            WindowPresence.bringForward(entry.window)
            return
        }
        let model = ApprovalSheetModel(request: request, answer: answer)
        let id = request.id
        let hosting = NSHostingController(rootView: ApprovalSheet(model: model) { [weak self] in self?.close(id) })
        hosting.sizingOptions = [.preferredContentSize]
        let window = NSWindow(contentViewController: hosting)
        window.title = String(localized: "Approval request \(request.code)")
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        windows[id] = (window, model)
        WindowPresence.opened()
        WindowPresence.bringForward(window)
    }

    /// A request that ran out or was answered elsewhere: its sheet, if open, ends with a short line.
    func gone(_ request: ApprovalRequest, _ reason: ApprovalGone) {
        windows[request.id]?.model.gone(reason)
    }

    func isOpen(_ request: ApprovalRequest) -> Bool { windows[request.id] != nil }

    private func close(_ id: String) {
        windows[id]?.window.close()
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              let entry = windows.first(where: { $0.value.window === window }) else { return }
        windows[entry.key] = nil
        WindowPresence.closed()
    }
}
