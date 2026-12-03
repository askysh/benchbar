import Foundation
import Testing
@testable import BenchBar

@Suite("Approval request models")
struct ApprovalModelsTests {
    @Test func decodesTheRequestsOfApprovalsJSON() throws {
        let list = try BenchJSON.decode(ApprovalList.self, from: try Fixture.data("approvals"))
        #expect(list.approvals.map(\.code) == ["K7P2QX", "M4RTNH"])
        let first = try #require(list.approvals.first)
        #expect(first.id == "0f3a9c61d2b84e57")
        #expect(first.tool == "benchbar_app_add")
        #expect(first.planTool == "benchbar_app_add_plan")
        #expect(first.bench == "/Users/you/dev/main-v16-bench")
        #expect(first.client == "claude-code")
        #expect(first.state == "pending")
        #expect(first.expiresIn == 540)
        #expect(first.plan?.hasPrefix("Add hrms (version-16)") == true)
        #expect(first.decidedAt == nil)
        #expect(first.decidedBy == nil)
        #expect(first.created == 1796138400.5)
        #expect(first.expires == 1796139000.5)
        // a client that did not name itself
        #expect(list.approvals[1].client == nil)
        #expect(list.skipped.isEmpty)
    }

    @Test func anEmptyListIsAListWithNothingToDo() throws {
        let list = try BenchJSON.decode(ApprovalList.self, from: try Fixture.data("approvals-empty"))
        #expect(list.approvals.isEmpty)
    }

    @Test func theArgumentsComeBackSortedAndIndented() throws {
        let list = try BenchJSON.decode(ApprovalList.self, from: try Fixture.data("approvals"))
        let text = try #require(list.approvals.first).argumentsText
        #expect(text.contains("\"bench\" : \"/Users/you/dev/main-v16-bench\""))
        #expect(text.contains("\"install_on\""))
        #expect(text.contains("macdev.localhost"))
        // sorted: apps before bench
        #expect(try #require(text.range(of: "\"apps\"")).lowerBound < (try #require(text.range(of: "\"bench\"")).lowerBound))
        #expect(text.contains("\n"), "indented")
        // a slash stays a slash
        #expect(!text.contains("\\/"))
    }

    @Test func noArgumentsIsNoText() throws {
        let json = #"{"schema_version":1,"approvals":[{"id":"a","code":"AAAAAA","tool":"t","created":1,"expires":2,"state":"pending"}]}"#
        let list = try BenchJSON.decode(ApprovalList.self, from: Data(json.utf8))
        #expect(try #require(list.approvals.first).argumentsText == "")
    }

    /// Everything but id, code, tool, created, expires and state may be missing or odd.
    @Test func aRequestNeedsOnlyWhatItIsAnsweredWith() throws {
        let json = #"{"schema_version":1,"approvals":[{"id":"a","code":"AAAAAA","tool":"t","created":1,"expires":2,"state":"pending","plan":7,"client":false,"arguments":"x","expires_in":"soon"}]}"#
        let list = try BenchJSON.decode(ApprovalList.self, from: Data(json.utf8))
        let request = try #require(list.approvals.first)
        #expect(request.plan == nil)
        #expect(request.client == nil)
        #expect(request.arguments == nil)
        #expect(request.expiresIn == nil)
    }

    @Test func anEntryThatDoesNotDecodeIsSkippedAndNamed() throws {
        let json = #"{"schema_version":1,"approvals":[{"id":"a","code":"AAAAAA","tool":"t","created":1,"expires":2,"state":"pending"},{"id":"b","tool":"t"}]}"#
        let list = try BenchJSON.decode(ApprovalList.self, from: Data(json.utf8))
        #expect(list.approvals.map(\.id) == ["a"])
        #expect(list.skipped.count == 1)
    }

    @Test func aNewerSchemaIsRefused() {
        let json = #"{"schema_version":2,"approvals":[]}"#
        #expect(throws: CLIError.unsupportedSchema(found: 2, supported: 1)) {
            try BenchJSON.decode(ApprovalList.self, from: Data(json.utf8))
        }
    }

    @Test func aListWithoutItsListIsNotAnEmptyList() {
        #expect(throws: CLIError.self) {
            try BenchJSON.decode(ApprovalList.self, from: Data(#"{"schema_version":1}"#.utf8))
        }
    }

    func request(expires: Double, state: String = "pending") -> ApprovalRequest {
        ApprovalRequest(id: "i", code: "K7P2QX", tool: "t", created: expires - 600, expires: expires, state: state)
    }

    @Test func theTimeLeftComesFromTheClock() {
        let now = Date(timeIntervalSince1970: 1000)
        #expect(request(expires: 1042.9).secondsLeft(at: now) == 42)
        #expect(request(expires: 1042.9).isOpen(at: now))
        #expect(request(expires: 1000).secondsLeft(at: now) == 0)
        #expect(!request(expires: 1000).isOpen(at: now), "the moment it runs out")
        #expect(request(expires: 900).secondsLeft(at: now) == 0)
        #expect(!request(expires: 2000, state: "approved").isOpen(at: now), "answered")
    }

    @Test func onlyACodeOfTheAlphabetGoesOntoACommandLine() {
        for good in ["K7P2QX", "ABCDEF", "234567"] { #expect(ApprovalRequest.isSafe(code: good), "\(good)") }
        for bad in ["", "K7P", "-K7P2QX", "--yes", "k7p2qx", "K7 P2QX", "K7P2QX;ls", "K7P2QXK7P2QXK", "K7P2Q\u{00C9}"] {
            #expect(!ApprovalRequest.isSafe(code: bad), "\(bad)")
        }
    }
}
