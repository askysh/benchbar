import Foundation
import Testing
@testable import BenchBar

/// The poller: when `benchbar approvals --json` runs, and what the store makes of its answer.
@Suite("Approval store", .serialized)
struct ApprovalStoreTests {
    /// What the fake CLI answers: the requests `approvals --json` lists, and how `approve` and `reject` end.
    nonisolated final class Script: @unchecked Sendable {
        private let lock = NSLock()
        private var _listed: [[String: Any]] = []
        private var _listFails: CLIError?
        private var _answer: @Sendable (String) -> CommandOutput = { _ in .ok("[OK] done") }

        var listed: [[String: Any]] {
            get { lock.withLock { _listed } }
            set { lock.withLock { _listed = newValue } }
        }
        var listFails: CLIError? {
            get { lock.withLock { _listFails } }
            set { lock.withLock { _listFails = newValue } }
        }
        func answers(_ answer: @escaping @Sendable (String) -> CommandOutput) { lock.withLock { _answer = answer } }

        func respond(_ arguments: [String]) throws(CLIError) -> CommandOutput {
            if arguments.first == "approvals" {
                if let failure = listFails { throw failure }
                let body: [String: Any] = ["schema_version": 1, "approvals": listed]
                let data = (try? JSONSerialization.data(withJSONObject: body)) ?? Data()
                return .ok(String(decoding: data, as: UTF8.self))
            }
            return lock.withLock { _answer }(arguments.first ?? "")
        }
    }

    nonisolated final class Told: @unchecked Sendable {
        private let lock = NSLock()
        private var _new: [String] = []
        private var _gone: [(String, ApprovalGone)] = []
        var new: [String] { lock.withLock { _new } }
        var gone: [(String, ApprovalGone)] { lock.withLock { _gone } }
        func add(new code: String) { lock.withLock { _new.append(code) } }
        func add(gone code: String, _ reason: ApprovalGone) { lock.withLock { _gone.append((code, reason)) } }
    }

    struct Rig {
        let dir: TempDir
        let folder: URL
        let script = Script()
        let runner: FakeRunner
        let time = SimulatedTime()
        let told = Told()
        let store: ApprovalStore

        init() throws {
            dir = try TempDir()
            folder = dir.url.appendingPathComponent("mcp-approvals", isDirectory: true)
            let script = script
            runner = FakeRunner { arguments throws(CLIError) in try script.respond(arguments) }
            var client = CLIClient(executable: URL(fileURLWithPath: "/Users/you/.local/bin/benchbar"), runner: runner)
            client.locator.home = URL(fileURLWithPath: "/Users/you")
            let time = time
            let folder = folder
            store = ApprovalStore(folder: folder, client: { client }, sleeper: time, now: { time.now })
            let told = told
            store.onNew = { told.add(new: $0.code) }
            store.onGone = { told.add(gone: $0.code, $1) }
        }

        /// A request as `approvals --json` prints it, `left` seconds before it runs out at the simulated clock.
        func entry(_ code: String, left: Double = 540, id: String? = nil) -> [String: Any] {
            let expires = time.now.timeIntervalSince1970 + left
            return ["id": id ?? "id-\(code)", "code": code, "tool": "benchbar_app_add", "state": "pending",
                    "created": expires - 600, "expires": expires, "plan": "the plan of \(code)", "bench": "main-v16-bench"]
        }

        /// A record file is in the folder (the server wrote one).
        func writeRecord(_ name: String = "0f3a9c61d2b84e57.json") throws {
            try dir.write("mcp-approvals/\(name)", "{}")
        }

        var listCalls: Int { runner.calls.filter { $0.arguments.first == "approvals" }.count }
    }

    // MARK: when the CLI runs

    @Test func withoutAFolderNothingRuns() async throws {
        let rig = try Rig()
        await rig.store.check()
        #expect(rig.runner.calls.isEmpty)
        #expect(rig.store.pending.isEmpty)
        #expect(!rig.store.isPolling)
    }

    @Test func aFolderWithoutARecordFileIsNoReasonToRunIt() async throws {
        let rig = try Rig()
        try rig.dir.write("mcp-approvals/.lock", "")
        try rig.dir.write("mcp-approvals/.0f3a.1234.tmp", "{}")
        await rig.store.check()
        #expect(rig.runner.calls.isEmpty)
    }

    @Test func aRecordFileMakesOneReadWithTheQueryPriorityArguments() async throws {
        let rig = try Rig()
        try rig.writeRecord()
        await rig.store.check()
        #expect(rig.listCalls == 1)
        #expect(rig.runner.calls.first?.arguments == ["approvals", "--json"])
        #expect(!rig.store.isPolling, "nothing waits, so nothing polls")
    }

    @Test func aRequestIsToldOnceWhateverHowOftenItIsRead() async throws {
        let rig = try Rig()
        try rig.writeRecord()
        rig.script.listed = [rig.entry("K7P2QX")]
        await rig.store.check()
        await rig.store.check()
        await rig.store.check()
        #expect(rig.told.new == ["K7P2QX"])
        #expect(rig.store.pending.map(\.code) == ["K7P2QX"])
    }

    @Test func requestsComeOldestFirstAndEachIsToldOnce() async throws {
        let rig = try Rig()
        try rig.writeRecord()
        var late = rig.entry("LATERR", left: 590)
        late["created"] = (late["created"] as? Double ?? 0) + 30
        rig.script.listed = [late, rig.entry("EARLYR", left: 500)]
        await rig.store.check()
        #expect(rig.store.pending.map(\.code) == ["EARLYR", "LATERR"])
        #expect(Set(rig.told.new) == ["EARLYR", "LATERR"])
    }

    // MARK: while a request waits

    @Test func whileARequestWaitsTheCLIIsReadEveryTenSeconds() async throws {
        let rig = try Rig()
        try rig.writeRecord()
        rig.script.listed = [rig.entry("K7P2QX")]
        await rig.store.check()
        #expect(rig.store.isPolling)
        #expect(await waitForCondition { rig.time.isWaiting })
        #expect(rig.time.sleeps == [ApprovalStore.pollInterval])
        #expect(rig.listCalls == 1)

        rig.time.wake()
        #expect(await waitForCondition { rig.listCalls == 2 })
        #expect(await waitForCondition { rig.time.isWaiting }, "and waits again")
        #expect(rig.told.new == ["K7P2QX"], "a second read tells nothing twice")
    }

    @Test func thePollStopsWithTheLastRequest() async throws {
        let rig = try Rig()
        try rig.writeRecord()
        rig.script.listed = [rig.entry("K7P2QX")]
        await rig.store.check()
        #expect(await waitForCondition { rig.time.isWaiting })

        // answered in a terminal: the record is settled, the list is empty
        rig.script.listed = []
        rig.time.wake()
        #expect(await waitForCondition { rig.store.pending.isEmpty })
        #expect(await waitForCondition { !rig.store.isPolling })
        #expect(rig.told.gone.map(\.0) == ["K7P2QX"])
        #expect(rig.told.gone.first?.1 == .answeredElsewhere)
        let calls = rig.listCalls
        rig.time.wake()
        try await Task.sleep(for: .milliseconds(50))
        #expect(rig.listCalls == calls, "nothing runs at rest again")
    }

    @Test func aRequestThatRanOutIsGoneWithThatReason() async throws {
        let rig = try Rig()
        try rig.writeRecord()
        rig.script.listed = [rig.entry("K7P2QX", left: 20)]
        await rig.store.check()
        #expect(await waitForCondition { rig.time.isWaiting })

        // the CLI lists only open requests: ten minutes later, nothing, and the clock is past its end
        rig.script.listed = []
        rig.time.advance(by: 30)
        rig.time.wake()
        #expect(await waitForCondition { !rig.told.gone.isEmpty })
        #expect(rig.told.gone.first?.1 == .expired)
    }

    @Test func aRequestTheClockSaysRanOutIsNotKept() async throws {
        let rig = try Rig()
        try rig.writeRecord()
        // listed as pending, but its end has passed (the CLI read it a moment before)
        rig.script.listed = [rig.entry("K7P2QX", left: -1)]
        await rig.store.check()
        #expect(rig.store.pending.isEmpty)
        #expect(rig.told.new.isEmpty, "a request past its end is not announced")
    }

    @Test func aFailedReadSaysNothingAboutTheRequests() async throws {
        let rig = try Rig()
        try rig.writeRecord()
        rig.script.listed = [rig.entry("K7P2QX")]
        await rig.store.check()
        rig.script.listFails = .timedOut(command: "approvals", seconds: 20)
        await rig.store.check()
        #expect(rig.store.pending.map(\.code) == ["K7P2QX"])
        #expect(rig.told.gone.isEmpty)
    }

    @Test func aFolderThatIsGoneEndsTheRequestsWithoutTheCLI() async throws {
        let rig = try Rig()
        try rig.writeRecord()
        rig.script.listed = [rig.entry("K7P2QX")]
        await rig.store.check()
        // a cleanup tool removed the files; the poll still asks, and the CLI says: none
        rig.script.listed = []
        try FileManager.default.removeItem(at: rig.folder)
        await rig.store.check()
        #expect(rig.store.pending.isEmpty)
    }

    @Test func aCLIWithoutTheCommandIsAskedNoMore() async throws {
        let rig = try Rig()
        try rig.writeRecord()
        rig.script.listFails = .failed(command: "approvals", exitCode: 1, message: "Unknown command: approvals")
        await rig.store.check()
        #expect(rig.store.unavailable)
        await rig.store.check()
        rig.store.requestCheck()
        #expect(rig.listCalls == 1)
    }

    // MARK: the person's answer

    @Test func approvingRunsTheCLIAndTakesTheRequestOffTheList() async throws {
        let rig = try Rig()
        try rig.writeRecord()
        rig.script.listed = [rig.entry("K7P2QX")]
        await rig.store.check()
        let request = try #require(rig.store.pending.first)

        let outcome = await rig.store.answer(request, .approve)
        #expect(outcome == .done)
        #expect(rig.store.pending.isEmpty)
        let answer = try #require(rig.runner.calls.last)
        #expect(answer.arguments == ["approve", "K7P2QX", "--plain"])
        #expect(answer.environment["BENCHBAR_APPROVER"] == "app")
        #expect(rig.told.gone.isEmpty, "a request this app answered is not 'answered elsewhere'")
        #expect(await waitForCondition { !rig.store.isPolling })
    }

    @Test func aListReadBeforeTheAnswerDoesNotBringTheRequestBack() async throws {
        let rig = try Rig()
        try rig.writeRecord()
        rig.script.listed = [rig.entry("K7P2QX")]
        await rig.store.check()
        let request = try #require(rig.store.pending.first)
        _ = await rig.store.answer(request, .reject)
        // a read that started before the CLI wrote the answer still lists it
        await rig.store.check()
        #expect(rig.store.pending.isEmpty)
        #expect(rig.told.new == ["K7P2QX"], "told once, not again")
    }

    @Test func aRefusedAnswerForARequestThatIsGoneEndsTheSheetWithALine() async throws {
        let rig = try Rig()
        try rig.writeRecord()
        rig.script.listed = [rig.entry("K7P2QX")]
        await rig.store.check()
        let request = try #require(rig.store.pending.first)
        // answered in the terminal a second before the click
        rig.script.listed = []
        rig.script.answers { _ in CommandOutput(exitCode: 1, stdout: "", stderr: "[FAIL] The approval request K7P2QX was answered already (approved).") }

        let outcome = await rig.store.answer(request, .approve)
        #expect(outcome == .gone(.answeredElsewhere))
        #expect(rig.store.pending.isEmpty)
    }

    @Test func aRefusedAnswerForARequestThatRanOutSaysSo() async throws {
        let rig = try Rig()
        try rig.writeRecord()
        rig.script.listed = [rig.entry("K7P2QX", left: 5)]
        await rig.store.check()
        let request = try #require(rig.store.pending.first)
        rig.time.advance(by: 10)
        rig.script.listed = []
        rig.script.answers { _ in CommandOutput(exitCode: 1, stdout: "", stderr: "[FAIL] The approval request K7P2QX ran out.") }
        #expect(await rig.store.answer(request, .approve) == .gone(.expired))
    }

    @Test func aRefusedAnswerForAnOpenRequestIsAnError() async throws {
        let rig = try Rig()
        try rig.writeRecord()
        rig.script.listed = [rig.entry("K7P2QX")]
        await rig.store.check()
        let request = try #require(rig.store.pending.first)
        rig.script.answers { _ in CommandOutput(exitCode: 1, stdout: "", stderr: "[FAIL] benchbar approve needs a person at a terminal, and this run has none.") }

        let outcome = await rig.store.answer(request, .approve)
        guard case .failed(let message) = outcome else { Issue.record("expected a failure, got \(outcome)"); return }
        #expect(message.contains("needs a person at a terminal"))
        #expect(rig.store.pending.map(\.code) == ["K7P2QX"], "still open: the person can try again")
    }

    // MARK: the folder

    @Test func theServerWritingARecordIsHeardAndRead() async throws {
        let rig = try Rig()
        try FileManager.default.createDirectory(at: rig.folder, withIntermediateDirectories: true)
        rig.store.start()
        defer { rig.store.stop() }
        try await Task.sleep(for: .milliseconds(100))
        #expect(rig.listCalls == 0, "an empty folder starts no process")

        rig.script.listed = [rig.entry("K7P2QX")]
        try rig.writeRecord()
        #expect(await waitForCondition { rig.told.new == ["K7P2QX"] })
        #expect(rig.store.pending.map(\.code) == ["K7P2QX"])
    }

    @Test func aFolderThatAppearsLaterIsWatchedToo() async throws {
        let rig = try Rig()
        // the state folder exists, the approvals folder does not yet
        try FileManager.default.createDirectory(at: rig.dir.url, withIntermediateDirectories: true)
        rig.store.start()
        defer { rig.store.stop() }
        rig.script.listed = [rig.entry("K7P2QX")]
        try rig.writeRecord()
        #expect(await waitForCondition { rig.told.new == ["K7P2QX"] })
    }
}
