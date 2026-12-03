import Foundation

/// The count of the menu bar item of approval requests. The plural forms are in the String Catalog,
/// next to the ones in Wording.swift.
nonisolated extension Wording {
    /// "Review 1 approval request…", "Review 3 approval requests…".
    static func approvalRequestsMenu(_ n: Int) -> String { String(localized: "Review \(n) approval requests…") }
}
