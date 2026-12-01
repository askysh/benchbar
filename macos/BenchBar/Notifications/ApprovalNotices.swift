import Foundation
import UserNotifications

/// The notification of an approval request: "An agent asks to run benchbar_app_add on main-v16-bench",
/// with the code the agent names in its chat. Pure words and values, so the tests read them without
/// the notification center.
///
/// The banner has two buttons, and neither one answers: both open the sheet that shows the whole
/// plan, and the answer is a click there. A decision that changes a bench is never one click from
/// a banner whose text an agent can influence (the bench it names, the client's name).
nonisolated enum ApprovalNotice {
    static let category = "benchbar.approval"
    static let approveAction = "benchbar.approval.approve"
    static let rejectAction = "benchbar.approval.reject"
    /// One thread for every request, so several of them group in Notification Center.
    static let thread = "benchbar.approvals"
    /// The longest a name that came from the agent is shown in a notice.
    static let nameLimit = 48

    static func identifier(_ request: ApprovalRequest) -> String { "benchbar.approval.\(request.id)" }

    /// "main-v16-bench" for a bench named by path or by name; nil when the agent named none.
    static func benchName(_ bench: String?) -> String? {
        guard let bench else { return nil }
        let trimmed = bench.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let name = trimmed.contains("/") ? URL(fileURLWithPath: trimmed).lastPathComponent : trimmed
        return shown(name)
    }

    /// Text from the agent or its client as one short line: no control characters, no line breaks, cut.
    static func shown(_ text: String, limit: Int = nameLimit) -> String {
        let clean = String(text.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })
            .trimmingCharacters(in: .whitespaces)
        return clean.count > limit ? String(clean.prefix(limit)) + "…" : clean
    }

    static func title(_ request: ApprovalRequest) -> String {
        let tool = shown(request.tool)
        if let bench = benchName(request.bench) { return String(localized: "An agent asks to run \(tool) on \(bench)") }
        return String(localized: "An agent asks to run \(tool)")
    }

    static func body(_ request: ApprovalRequest) -> String {
        let code = shown(request.code, limit: 12)
        return String(localized: "Code \(code). Open BenchBar to read the plan, then approve or reject it.")
    }

    static func make(_ request: ApprovalRequest) -> OutgoingNotice {
        OutgoingNotice(identifier: identifier(request), title: title(request), body: body(request), thread: thread,
                       bench: "", sound: true, category: category, approval: request.code)
    }

    /// The banner's buttons, which open the app (`.foreground`) on the sheet.
    static func systemCategory() -> UNNotificationCategory {
        UNNotificationCategory(
            identifier: category,
            actions: [UNNotificationAction(identifier: approveAction, title: String(localized: "Review and Approve"), options: [.foreground]),
                      UNNotificationAction(identifier: rejectAction, title: String(localized: "Review and Reject"), options: [.foreground])],
            intentIdentifiers: [], options: [])
    }
}
