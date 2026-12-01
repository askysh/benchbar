import Foundation
import Testing
@testable import BenchBar

/// What the app asks of the CLI for approval requests, and the words it says them with: the
/// arguments and the environment that make `approve` and `reject` the person's answer.
@Suite("Approval CLI calls")
struct ApprovalClientTests {
    let executable = URL(fileURLWithPath: "/Users/you/.local/bin/benchbar")

    func client(_ runner: FakeRunner) -> CLIClient {
        var client = CLIClient(executable: executable, runner: runner)
        client.locator.home = URL(fileURLWithPath: "/Users/you")
        return client
    }

    @Test func approvalsReadsTheListAndChangesNothing() async throws {
        let json = try Fixture.string("approvals")
        let runner = FakeRunner { _ in .ok(json) }
        let list = try await client(runner).approvals()
        #expect(list.map(\.code) == ["K7P2QX", "M4RTNH"])
        let call = try #require(runner.calls.first)
        #expect(call.arguments == ["approvals", "--json"])
        #expect(call.environment["BENCHBAR_APPROVER"] == nil, "a read is nobody's answer")
        #expect(call.environment["BENCHBAR_APP_PID"] == nil)
        #expect(call.environment["BENCHBAR_NONINTERACTIVE"] == nil)
        #expect(call.environment["BENCHBAR_CALLER"] == "app")
    }

    @Test func approveRunsTheCLIAsTheAppWithThePersonsEnvironment() async throws {
        let runner = FakeRunner { _ in .ok("[OK] approved") }
        try await client(runner).answer(.approve, code: "K7P2QX")
        let call = try #require(runner.calls.first)
        #expect(call.arguments == ["approve", "K7P2QX", "--plain"])
        #expect(!call.arguments.contains("--yes"), "approve never takes a yes from a command line")
        #expect(call.environment["BENCHBAR_APPROVER"] == "app")
        #expect(call.environment["BENCHBAR_APP_PID"] == String(ProcessInfo.processInfo.processIdentifier))
        // a mode the app's own environment may carry does not turn the answer into a refusal
        #expect(call.environment["BENCHBAR_NONINTERACTIVE"] == "0")
        #expect(call.environment["BENCHBAR_SUDO"] == nil, "no password dialog for an answer")
    }

    @Test func rejectRunsTheSameWay() async throws {
        let runner = FakeRunner { _ in .ok("[OK] rejected") }
        try await client(runner).answer(.reject, code: "M4RTNH")
        let call = try #require(runner.calls.first)
        #expect(call.arguments == ["reject", "M4RTNH", "--plain"])
        #expect(call.environment["BENCHBAR_APPROVER"] == "app")
        #expect(call.environment["BENCHBAR_APP_PID"] == String(ProcessInfo.processInfo.processIdentifier))
        #expect(call.environment["BENCHBAR_NONINTERACTIVE"] == "0")
    }

    @Test func theEnvironmentIsTheLanGuardsProofPlusTheApprover() {
        #expect(CLIClient.approver == [
            "BENCHBAR_APPROVER": "app", "BENCHBAR_NONINTERACTIVE": "0",
            "BENCHBAR_APP_PID": String(ProcessInfo.processInfo.processIdentifier),
        ])
        // the same pid word the lan-guard path sends with BENCHBAR_SUDO=gui
        #expect(CLIClient.guiSudo["BENCHBAR_APP_PID"] == CLIClient.approver["BENCHBAR_APP_PID"])
    }

    @Test func aCodeThatCouldBeAFlagNeverReachesTheCommandLine() async {
        let runner = FakeRunner { _ in .ok("") }
        for bad in ["--yes", "-h", "", "K7P2QX --json", "k7p2qx"] {
            await #expect(throws: CLIError.self) { try await client(runner).answer(.approve, code: bad) }
        }
        #expect(runner.calls.isEmpty)
    }

    @Test func aRefusalCarriesTheCLIsOwnSentence() async throws {
        let runner = FakeRunner { _ in
            CommandOutput(exitCode: 1, stdout: "", stderr: "[FAIL] The approval request K7P2QX ran out. The agent has to make its plan again.")
        }
        do {
            try await client(runner).answer(.approve, code: "K7P2QX")
            Issue.record("a refusal must throw")
        } catch {
            guard case .failed(let command, let code, let message) = error else { throw error }
            #expect(command == "approve")
            #expect(code == 1)
            #expect(message.contains("ran out"))
            #expect(!message.contains("[FAIL]"))
        }
    }

    @Test func aCLIWithoutTheCommandIsRecognised() async {
        let runner = FakeRunner { _ in CommandOutput(exitCode: 1, stdout: "", stderr: "[FAIL] Unknown command: approvals") }
        do {
            _ = try await client(runner).approvals()
            Issue.record("must throw")
        } catch {
            #expect(error.isUnknownCommand)
        }
    }
}
