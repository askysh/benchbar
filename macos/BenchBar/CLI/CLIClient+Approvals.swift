import Foundation

/// The person's answer to an approval request.
nonisolated enum ApprovalAnswer: String, Sendable, Equatable {
    case approve
    case reject
}

/// Approval requests of `benchbar mcp` through the CLI. The records are the CLI's: the app reads
/// them with `approvals --json` and answers with `approve` and `reject`, and writes nothing itself.
extension CLIClient {
    /// The environment words that make `approve` and `reject` count as the person's answer.
    /// BENCHBAR_APPROVER=app says the app asks, BENCHBAR_APP_PID names this process (the CLI
    /// walks up from itself to find it, as it does for `lan-guard`), and BENCHBAR_NONINTERACTIVE=0
    /// stands against a mode the app's own environment may carry. The click on a sheet that showed
    /// the whole plan is the decision; `approve` asks no question of its own when the app runs it.
    static var approver: [String: String] {
        ["BENCHBAR_APPROVER": "app", "BENCHBAR_NONINTERACTIVE": "0"].merging(appCaller) { _, new in new }
    }

    /// `approvals --json`. Read only. A CLI without the command exits non zero: `.failed`.
    func approvals() async throws(CLIError) -> [ApprovalRequest] {
        let output = try await run(["approvals", "--json"], timeout: Timeout.query, acceptExitCodes: [0], qos: .utility)
        let list = try BenchJSON.decode(ApprovalList.self, from: Data(output.stdout.utf8))
        reportSkipped("approvals", list.skipped)
        return list.approvals
    }

    /// The arguments of `approve CODE` or `reject CODE`. `--plain`: the app shows its own words.
    static func approvalArguments(_ answer: ApprovalAnswer, code: String) -> [String] {
        [answer.rawValue, code, "--plain"]
    }

    /// `approve CODE` or `reject CODE`, as the person's answer (see `approver`). The CLI writes
    /// the record. It refuses a request that ran out or was answered elsewhere, and says so.
    @discardableResult
    func answer(_ answer: ApprovalAnswer, code: String) async throws(CLIError) -> CommandOutput {
        guard ApprovalRequest.isSafe(code: code) else {
            throw .failed(command: answer.rawValue, exitCode: 1, message: String(localized: "That is not the code of an approval request."))
        }
        return try await run(Self.approvalArguments(answer, code: code), timeout: Timeout.action, acceptExitCodes: [0],
                             extraEnvironment: Self.approver)
    }
}
